class Current < ActiveSupport::CurrentAttributes
  # live_updates: the request's pending broadcasts (LiveUpdates).
  attribute :user, :settings, :live_updates
end
