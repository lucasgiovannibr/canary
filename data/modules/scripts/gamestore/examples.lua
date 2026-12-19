-- Examples of the states of the Store over offers of the real catalog, to see each one working in the client.
-- enabled = false turns all of them off and brings back the prices and states of the catalog.
--   offer, count: which offer (name and, when sold in more than one amount, the amount)
--   state: STATE_NEW, STATE_SALE (needs price, lower than the one of the catalog) or STATE_TIMED
--   validUntil: last day of the sale: a date ("2026-12-31") or a day of the month, for a sale that comes back every
--     month (31 = always on). After it the offer goes back to the price of the catalog by itself
--   disabledReason: the offer is shown greyed out, with this text
--   home: also shown on the Home page
return {
	enabled = true,
	offers = {
		-- one product with a state in each amount
		{ offer = "Great Mana Potion", count = 100, state = GameStore.States.STATE_NEW },
		{ offer = "Great Mana Potion", count = 250, state = GameStore.States.STATE_SALE, price = 20, validUntil = 31 },
		{ offer = "Blazing Unicorn", state = GameStore.States.STATE_SALE, price = 609, validUntil = 31, home = true },
		{ offer = "Doombringer", state = GameStore.States.STATE_TIMED },
		{ offer = "Batcat", disabledReason = "This product is currently not available." },
		{ offer = "Full Dragon Knight Outfit", state = GameStore.States.STATE_TIMED, home = true },
		{ offer = "Full Evoker Outfit", state = GameStore.States.STATE_SALE, price = 630, validUntil = 31 },
		{ offer = "Podium of Renown", state = GameStore.States.STATE_SALE, price = 400, validUntil = 31 },
	},
}
