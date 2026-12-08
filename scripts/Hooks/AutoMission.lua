local AutoMission = {}

function AutoMission.onMissionLoadEnd()
    DCS.setPause(false)
end

function AutoMission.onSimulationPause()
    DCS.exitProcess()
end

DCS.setUserCallbacks(AutoMission)
