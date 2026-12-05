-- Register the shared conversation and log host once per installation.
--@ module=true
local components=reqscript('internal/resident-contracts/components')
local dialogue=reqscript('internal/resident-contracts/dialogue')
hooks={reset=dialogue.reset_world}
overlays={trade_on_ground=dialogue.TradeOnGround}
if components.enabled('interaction') or components.enabled('trade-orders') then
    local journal=reqscript('internal/resident-contracts/quest_log')
    local tracker=reqscript('internal/resident-contracts/tracker')
    local map_markers=reqscript('internal/resident-contracts/map_markers')
    overlays.conversation=dialogue.Conversation
    overlays.agreements=journal.Agreements
    overlays.navigation=tracker.Navigation
    overlays.travel_map=map_markers.Travel
end
