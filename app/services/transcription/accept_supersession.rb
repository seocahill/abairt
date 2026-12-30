# frozen_string_literal: true

module Transcription
  # A person accepts a `supersede` candidate (see ProposeSupersession): the
  # line is superseded by the line kept in its place, and so left out of the
  # read-along, captions, search, training data and counts.
  #
  # With both lines locked, each must still be exactly as it was proposed
  # (LineSnapshot: text, translation, times, speaker, credit, confirmation,
  # clip, supersession, last update), the line unconfirmed, and the pair
  # allowed (same recording, no chains). Then the line's superseded_by is set,
  # versioned with who and via "supersede", and the candidate marked accepted,
  # in one transaction. Nothing else on either line changes: text, clip,
  # notes, credit, history and ids all stay. Undone by RevertSupersession.
  #
  #   service = Transcription::AcceptSupersession.new(candidate, by: admin)
  #   service.call  # => true, or false with service.error
  class AcceptSupersession
    VIA = "supersede"

    class Refused < StandardError; end

    attr_reader :error

    def self.call(...)
      new(...).call
    end

    def initialize(candidate, by:, via: nil)
      @candidate = candidate
      @user = by
      @resolved_via = via
    end

    def call
      ActiveRecord::Base.transaction do
        @candidate.lock!
        entry = @candidate.dictionary_entry.lock!
        retained = @candidate.retained_entry.lock!
        check!(entry, retained)

        PaperTrail.request(whodunnit: @user.id.to_s, controller_info: {via: VIA}) do
          entry.update!(superseded_by: retained, superseded_at: Time.current)
        end
        @candidate.update!(status: :accepted, resolved_by: @user, resolved_at: Time.current, resolved_via: @resolved_via)
      end
      true
    rescue Refused => e
      fail_with(e.message)
    rescue ActiveRecord::RecordInvalid => e
      fail_with(e.record.errors.full_messages.to_sentence)
    end

    private

    def check!(entry, retained)
      refuse!("Superseding this line has already been #{@candidate.status}.") unless @candidate.pending?
      refuse!(@candidate.errors.full_messages.to_sentence) unless @candidate.valid?
      refuse!("This line is confirmed. Deconfirm it first to supersede it.") if entry.confirmed?
      refuse!(changed(entry, @candidate.entry_snapshot, "This line")) unless LineSnapshot.of(entry) == @candidate.entry_snapshot
      refuse!(changed(retained, @candidate.retained_entry_snapshot, "The line it would keep")) unless LineSnapshot.of(retained) == @candidate.retained_entry_snapshot
      refusal = entry.supersession_refusal(retained)
      refuse!(refusal) if refusal
    end

    def changed(line, snapshot, name)
      fields = LineSnapshot.of(line).reject { |field, value| snapshot[field] == value }.keys - ["updated_at"]
      "#{name} has changed since this was proposed#{" (#{fields.map { |field| field.humanize(capitalize: false) }.to_sentence})" if fields.any?}. Nothing was changed; look at both lines again."
    end

    def refuse!(message)
      raise Refused, message
    end

    def fail_with(message)
      @error = message
      false
    end
  end
end
