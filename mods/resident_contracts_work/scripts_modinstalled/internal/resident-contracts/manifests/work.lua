-- Workshop manifest for Resident Contracts.
--@ module=true
manifest={
    id="work",
    suite_api=1,
    playable=true,
    requires={"culture", "transport"},
    entries={
        {
            entry="minecart",
            priority=5,
        },
        {
            entry="worksite_plugin",
            priority=10,
        },
        {
            entry="husbandry",
            priority=15,
        },
        {
            entry="field_crafts",
            priority=50,
        },
    },
}
