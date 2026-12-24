# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

class CommunicateSlackJob < ApplicationJob

  retry_on Service::Ticket::Article::Type::TemporaryDeliveryError, attempts: 4, wait: lambda { |executions|
    executions * 60.seconds
  }

  def perform(article_id)
    Service::Ticket::Article::Type::SlackMessage::Deliver.execute(article_id: article_id)
  end
end
