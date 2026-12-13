# frozen_string_literal: true

# Shared pieces of the redesigned browse pages (flag redesign): Listen,
# Words and Speakers each open with a title, a search box and the dialect
# areas as a row of chips.
module BrowseHelper
  # The dialect areas as the site names them, in the order the home page
  # lists them. Keys are User.dialects keys.
  DIALECT_NAMES = {
    "tuaisceart_mhaigh_eo" => "Tuaisceart Mhaigh Eo",
    "acaill" => "Acaill",
    "lár_chonnachta" => "Lár Chonnachta",
    "connacht_ó_thuaidh" => "Connachta ó Thuaidh",
    "canúintí_eile" => "Canúintí eile"
  }.freeze

  CHIP = "inline-flex min-h-9 items-center rounded-full px-3.5 text-sm"
  CHIP_CURRENT = "bg-moss text-white"
  CHIP_OTHER = "border border-rule bg-white text-ink-2 hover:border-moss"

  def dialect_name(key)
    DIALECT_NAMES.fetch(key.to_s) { key.to_s.humanize }
  end

  # One chip per dialect area plus "All of Mayo", linking to the same page
  # with every other filter kept.
  #   dialect_chips(->(dialect) { voice_recordings_path(dialect:, view: "map") }, current: params[:dialect])
  def dialect_chips(path_for, current:, frame: nil)
    chips = [[nil, "All of Mayo"]] + DIALECT_NAMES.to_a
    safe_join(chips.map do |key, name|
      selected = current.presence == key
      link_to name, path_for.call(key), class: [CHIP, selected ? CHIP_CURRENT : CHIP_OTHER],
        aria: {current: (selected ? "true" : nil)}, data: {turbo_frame: frame}
    end)
  end

  # A row of tag chips; the current one is filled and links back to no tag.
  def tag_chips(tags, path_for, current:, frame: nil)
    safe_join(tags.map do |tag|
      selected = current == tag.name
      link_to path_for.call(selected ? nil : tag.name), class: [CHIP, "min-h-8 gap-1.5 px-3 text-[13px]", selected ? CHIP_CURRENT : "bg-moss-soft text-moss hover:bg-moss-line"],
        aria: {current: (selected ? "true" : nil)}, data: {turbo_frame: frame} do
        safe_join([tag.name, tag_count(tag)], " ")
      end
    end)
  end

  private

  def tag_count(tag)
    content_tag(:span, number_with_delimiter(tag.taggings_count), class: "opacity-70 tabular-nums")
  end
end
