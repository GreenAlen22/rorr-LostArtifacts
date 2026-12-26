return {
    ui = { options = { lostartifacts = {
        header                    = "LOST ARTIFACTS",
        evolution_hud             = "Evolution: monster items on screen",
        ["evolution_hud.desc"]    = "Show the items monsters have gained under the difficulty bar.",
        evolution_stacks          = "Evolution: stacks per stage",
        ["evolution_stacks.desc"] = "How many stacks of the new item monsters gain each stage. Takes effect from the next stage.",
    } } },

    lostartifacts = {
        artifact = {
            chaos = {
                name        = "Chaos",
                pickupName  = "Artifact of Chaos",
                description = "Survivors and monsters can hurt their own allies.",
            },
            evolution = {
                name        = "Evolution",
                pickupName  = "Artifact of Evolution",
                description = "Monsters gain an item every stage.",
            },
            soul = {
                name        = "Soul",
                pickupName  = "Artifact of Soul",
                description = "Wisps rise from slain monsters.",
            },
            frailty = {
                name        = "Frailty",
                pickupName  = "Artifact of Frailty",
                description = "Fall damage is doubled and can kill.",
            },
            swarms = {
                name        = "Swarms",
                pickupName  = "Artifact of Swarms",
                description = "Twice as many monsters spawn, but each has half health.",
            },
            death = {
                name        = "Death",
                pickupName  = "Artifact of Death",
                description = "When one player dies, everyone dies.",
            },
            metamorphosis = {
                name        = "Metamorphosis",
                pickupName  = "Artifact of Metamorphosis",
                description = "Players become a random survivor every stage.",
            },
            vengeance = {
                name        = "Vengeance",
                pickupName  = "Artifact of Vengeance",
                description = "Your doppelganger invades every 10 minutes.",
            },
            devotion = {
                name        = "Devotion",
                pickupName  = "Artifact of Devotion",
                description = "Broken drones become Lemurian Eggs. Offer an item to hatch an ally. Every ally Lemurian gets the items offered.",
            },
            delusion = {
                name        = "Delusion",
                pickupName  = "Artifact of Delusion",
                description = "After the teleporter event, opened chests close again. Remember what was inside to gain a copy, or lose an item.",
            },
        },
        vengeance = {
            name = "Umbra of %s",
            text = "Relentless Doppelganger",
        },
        devotionEgg = {
            name = "Lemurian Egg",
            text = "Offer an item",
        },
        delusionChest = {
            name = "Remember...",
            text = "Remember...",
        },
        -- Unlock achievements: the name hints at the place, as vanilla's do.
        unlock = {
            soul = {
                name        = "Among the Elders",
                description = "Find the Artifact of Soul.",
            },
            frailty = {
                name        = "On the Edge",
                description = "Find the Artifact of Frailty.",
            },
            metamorphosis = {
                name        = "In the Damp",
                description = "Find the Artifact of Metamorphosis.",
            },
            devotion = {
                name        = "In the Thicket",
                description = "Find the Artifact of Devotion.",
            },
            swarms = {
                name        = "In the Nest",
                description = "Find the Artifact of Swarms.",
            },
            death = {
                name        = "In the Ashes",
                description = "Find the Artifact of Death.",
            },
            delusion = {
                name        = "Among the Tombs",
                description = "Find the Artifact of Delusion.",
            },
        },
    },
}
