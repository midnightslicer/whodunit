# Live updates (the TV, the GM's page, players' phones), sent once each per
# request. Resolving one night saves several players and then the game, and
# every save wants the TV drawn again: in a batch, each screen hears once,
# at the end, about how things stand by then.
#
# It also keeps the night's secret on the wire: every phone hears the same
# single "refresh" at dawn, where the phone of someone killed tonight used to
# hear one more than the others.
#
# ApplicationController wraps every request in a batch. Outside one (jobs,
# the console) an update goes out at once.
module LiveUpdates
  def self.batch
    return yield if Current.live_updates

    Current.live_updates = {}
    begin
      yield
    ensure
      pending = Current.live_updates
      Current.live_updates = nil
      pending&.each_value(&:call)
    end
  end

  # `key` says which screen this is for: a later update for the same screen
  # replaces an earlier one, and goes to the back of the queue: a night's
  # victim is saved first, but their phone hears in seat order like the rest.
  def self.send_once(key, &update)
    if Current.live_updates
      Current.live_updates.delete(key)
      Current.live_updates[key] = update
    else
      update.call
    end
  end

  # Tells whoever follows this stream to fetch their own page again. Only
  # the word "refresh" goes out, never any content.
  def self.refresh(*stream)
    send_once(Turbo::StreamsChannel.send(:stream_name_from, stream)) { Turbo::StreamsChannel.broadcast_refresh_to(*stream) }
  end
end
