require "test_helper"

# Every MCP write is recorded against the admin who connected the assistant,
# marked as made through it, so the history never says "system".
class AssistantAttributionTest < ActiveSupport::TestCase
  setup do
    @admin = users(:admin)
    @context = {user: @admin, host: "example.com"}
    @entry = dictionary_entries(:one)
  end

  test "save_translation records the admin and mcp_tool" do
    response = SaveTranslationTool.call(id: @entry.id, translation: "A new translation", server_context: @context)

    assert_not response.error?
    assert_equal "A new translation", @entry.reload.translation
    assert_attributed @entry.versions.last
  end

  test "a generated translation is still the admin's, not the model's" do
    TranslationService.any_instance.stubs(:translate).returns("A generated translation")

    response = SaveTranslationTool.call(id: @entry.id, generate: true, server_context: @context)

    assert_not response.error?
    assert_equal ["A generated translation", @admin], [@entry.reload.translation, @entry.translator]
    assert_attributed @entry.versions.last
  end

  test "set_entry_accuracy records the admin and mcp_tool when confirming and deconfirming" do
    SetEntryAccuracyTool.call(id: @entry.id, status: "confirmed", server_context: @context)
    assert @entry.reload.confirmed?
    assert_attributed @entry.versions.last

    SetEntryAccuracyTool.call(id: @entry.id, status: "unconfirmed", server_context: @context)
    assert @entry.reload.unconfirmed?
    assert_attributed @entry.versions.last
  end

  test "tag_entry changes tags, which aren't versioned, so it records nothing new" do
    assert_no_difference -> { @entry.versions.count } do
      response = TagEntryTool.call(id: @entry.id, add: ["seanfhocal"], server_context: @context)
      assert_not response.error?
    end
    assert_includes @entry.reload.tag_list, "seanfhocal"
  end

  test "create_dictionary_entry records the admin and mcp_tool on the new entry" do
    response = CreateDictionaryEntryTool.call(word_or_phrase: "focal nua", translation: "new word", server_context: @context)

    assert_not response.error?
    entry = DictionaryEntry.find(response.structured_content["id"])
    version = entry.versions.sole
    assert_equal "create", version.event
    assert_attributed version
  end

  test "create_dictionary_entry is refused, creating nothing, when the policy says no" do
    DictionaryEntryPolicy.any_instance.stubs(:create?).returns(false)

    assert_no_difference -> { DictionaryEntry.count } do
      response = CreateDictionaryEntryTool.call(word_or_phrase: "focal nua", server_context: @context)

      assert response.error?
      assert_equal "You are not authorized to perform that action.", response.content.first[:text]
    end
  end

  test "a write that fails inside the attribution leaves nothing behind for the next call or edit" do
    # The uniqueness check fails in save!, inside AssistantAttribution.as.
    assert_no_difference -> { PaperTrail::Version.count } do
      response = CreateDictionaryEntryTool.call(word_or_phrase: @entry.word_or_phrase, server_context: @context)
      assert_match "Validation failed", response.content.first[:text]
    end
    assert_nil PaperTrail.request.whodunnit
    assert_nil PaperTrail.request.controller_info

    assert_not SaveTranslationTool.call(id: @entry.id, translation: "Second call", server_context: @context).error?
    assert_attributed @entry.versions.last

    @entry.update!(translation: "Edited outside the assistant")
    assert_nil @entry.versions.last.whodunnit
    assert_nil @entry.versions.last.via
  end

  test "a translation saved through the assistant doesn't appear on the Assistant edits page" do
    PaperTrail.request(whodunnit: @admin.id.to_s, controller_info: {via: Transcription::CorrectAsr::VIA}) do
      @entry.update!(word_or_phrase: "Irish changed by the assistant")
    end
    before = AssistantEdits.new.versions.to_a

    SaveTranslationTool.call(id: @entry.id, translation: "Only the English", server_context: @context)

    assert_equal before, AssistantEdits.new.versions.to_a
  end

  private

  def assert_attributed(version)
    assert_equal [@admin.id.to_s, AssistantAttribution::VIA_TOOL], [version.whodunnit, version.via]
  end
end
