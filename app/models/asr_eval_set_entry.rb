# frozen_string_literal: true

# The ASR evaluation feature is retired (#203), but its tables stay until the
# owner decides to drop them. A row here still holds a foreign key to its
# dictionary entry, so this model only exists to keep DictionaryEntry's
# restrict_with_error guard: deleting such an entry fails with a message
# instead of a database error.
class AsrEvalSetEntry < ApplicationRecord
  belongs_to :dictionary_entry
end
