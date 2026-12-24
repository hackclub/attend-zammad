# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# How to find someone in Attend whom an agent added to a ticket. Kept apart from the preferences of the
# ticket, which its customer can read and change.
class Attend::AddedIdentifier < ApplicationModel
  self.table_name = 'attend_added_identifiers'

  KINDS = %w[emails slack_ids registration_ids].freeze

  belongs_to :ticket

  validates :kind, inclusion: { in: KINDS }
  validates :value, presence: true, length: { maximum: 250 }

  def self.add(ticket, identifiers)
    identifiers.each do |kind, values|
      values.each { |value| find_or_create_by!(ticket:, kind:, value:) }
    end
  end
end
