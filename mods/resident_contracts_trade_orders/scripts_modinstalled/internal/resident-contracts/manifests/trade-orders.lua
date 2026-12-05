-- Workshop manifest for Resident Contracts.
--@ module=true
manifest={
    id="trade-orders",
    suite_api=1,
    playable=true,
    requires={"culture", "transport", "native-trade-ui"},
    entries={
        {
            entry="adventure_economy",
            priority=40,
        },
        {
            entry="freight_animals",
            priority=63,
        },
        {
            entry="freight_convoys",
            priority=66,
        },
        {
            entry="trade_orders_plugin",
            priority=68,
        },
        {
            entry="freight_market",
            priority=69,
        },
    },
}
