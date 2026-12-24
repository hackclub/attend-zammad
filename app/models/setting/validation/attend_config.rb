# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Every way to change the settings ends here, also the API.
class Setting::Validation::AttendConfig < Setting::Validation::Base
  def run
    return result_success if value.blank?

    saved = record.state_current_was&.dig('value')
    return result_failed(__('Enter the API token for the new endpoint, the saved one is only sent to the endpoint it was saved with.')) if Attend::Client.token_of_other_endpoint?(value, saved)

    result_success
  end
end
