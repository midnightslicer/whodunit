// The GM's game page: seating, dealing and counting votes (controllers/lazy.js).
import DeckBuilderController from "../controllers/deck_builder_controller"
import SeatTapController from "../controllers/seat_tap_controller"
import SortableController from "../controllers/sortable_controller"
import VoteTallyController from "../controllers/vote_tally_controller"

export function register(application) {
  application.register("sortable", SortableController)
  application.register("seat-tap", SeatTapController)
  application.register("deck-builder", DeckBuilderController)
  application.register("vote-tally", VoteTallyController)
}
