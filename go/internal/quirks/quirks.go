// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Structured per-game compatibility quirks tracked from upstream Proton 11.
// Welcome to the Hall of Shame: a curated museum of bizarre Windows title quirks where games casually light their own shoes on fire unless we hand them a very specific environmental pacifier.

package quirks

// Contains reports whether needle is present in list.
func Contains(list []string, needle string) bool {
	for _, item := range list {
		if item == needle {
			return true
		}
	}
	return false
}

var (
	NomfdxgimanAppIDs = []string{
		"1331440", // FUSER
		"2620730", // DEVIATOR
		"2882920", // SSR Wives: The Murder Of My Winter Crush Demo
		"2712910", // Spark & Kling
	}

	NoopwrAppIDs = []string{
		"1172620", // Sea of Thieves
		"962130",  // Grounded
		"495420",  // State of Decay 2: Juggernaut Edition
		"976730",  // Halo: The Master Chief Collection
		"1017900", // Age of Empires: Definitive Edition
		"1056090", // Ori and the Will of the Wisps
		"1293830", // Forza Horizon 4
		"1551360", // Forza Horizon 5
		"813780",  // Age of Empires II: Definitive Edition
		"933110",  // Age of Empires III: Definitive Edition
		"1466860", // Age of Empires IV
		"1097840", // Gears 5
		"1244950", // Battletoads
		"1189800", // Bleeding Edge
		"1184050", // Gears Tactics
		"1240440", // Halo Infinite
		"1250410", // Microsoft Flight Simulator
		"1672970", // Minecraft Dungeons
		"1180660", // Tell Me Why
		"1238430", // Tell Me Why Chapter 2
		"1266670", // Tell Me Why Chapter 3
		"230410",  // Warframe
		"3513350", // Wuthering Waves
		"3728370",
	}

	NoforcelgaddAppIDs = []string{
		"2710",    // Act of War: Direct Action
		"1621680", // Sword and Fairy 4
		"888040",  // Metal Fatigue
	}

	// A museum of weird per-game workarounds because some studio shipped code held together by wet drywall and sheer fucking audacity.
	HidevggpuAppIDs = []string{
		"257420",  // Serious Sam 4
		"2021880", // Ara: History Untold
	}

	HideintelgpuAppIDs = []string{
		"1977170", // Jusant
	}

	HeapdelayfreeAppIDs = []string{
		"202990",  // Call of Duty: Black Ops II - Multiplayer
		"212910",  // Call of Duty: Black Ops II - Zombies
		"499100",  // Dark Parables: The Exiled Prince Collector's Edition
		"1404090", // Trivia Tricks
		"2052410", // WITCH ON THE HOLY NIGHT
		"789910",  // Planet of the Apes: Last Frontier
		"1183470", // Imperiums: Greek Wars
		"876340",  // VR Slots 3D
	}

	HeapzeromemoryAppIDs = []string{
		"21980",   // Call of Juarez: Bound in Blood
		"553850",  // Helldivers 2
		"2055290", // Sonic Colors: Ultimate
	}

	HeaptopdownAppIDs = []string{
		"71230",   // Crazy Taxi
		"3328910", // MySims Kingdom
	}

	NofsyncAppIDs = []string{
		"2630",    // Call of Duty 2
		"1060210", // Disaster Report 4: Summer Memories
		"414740",  // RAID: World War II
		"201510",  // Flatout 3
		"1233880", // Disgaea 4 Complete+
	}

	DisablenvapiAppIDs = []string{
		"1088850", // Marvel's Guardians of the Galaxy
		"1418100", // Swords of Legends Online
		"2080180", // Go Home Annie Demo
		"1939100", // Go Home Annie
		"435150",  // Divinity: Original Sin 2 - Definitive Edition
		"2176900", // Fablecraft
		"2853730", // Skull and Bones
		"1761380", // Otherworld Legends
	}

	DisablenvapiNonNvidiaAppIDs = []string{
		"1808500", // ARC Raiders
		"2073850", // The Finals
		"108710",  // Alan Wake
		"202750",  // Alan Wake's American Nightmare
		"505170",  // Carmageddon: Max Damage
		"255220",  // GRID Autosport
		"44350",   // GRID 2
		"407810",  // Hard Reset Redux
		"233130",  // Shadow Warrior
		"2067160", // Simulakros
		"2621010", // Simulakros Demo
		"368500",  // Assassin's Creed Syndicate
		"1524630", // KeepUp Survival
		"1233570", // Mirror's Edge Catalyst
		"292030",  // The Witcher 3: Wild Hunt - Remastered
	}

	HidenvgpuAppIDs = []string{
		"2698940", // The Crew Motorfest
	}

	ForcenvapiAppIDs = []string{
		"2395210", // Tony Hawk's Pro Skater 1 + 2
		"1577120", // The Quarry
	}

	HideapuAppIDs = []string{
		"1252330", // Deathloop
	}

	Fnad3d11AppIDs = []string{
		"249610",  // Galactic Arms Race
		"287240",  // Eterium Demo
		"280200",  // Eterium
		"312530",  // Duck Game
		"448230",  // AsteroidsHD
		"1072860", // Real Scary
		"512490",  // Zombie Estate 2
	}

	NoxaliaCompatAppIDs = []string{
		"247660",  // Deadly Premonition: The Director's Cut
		"1026680", // FINAL FANTASY VIII - REMASTERED
		"3513350", // Wuthering Waves
		"3837340", // FINAL FANTASY VII
	}

	NohardwareschedulingCompatAppIDs = []string{
		"275850",  // No Man's Sky
		"2012840", // Portal with RTX
	}

	DefaultCPULimits = map[string]string{
		"19900":   "16", // Far Cry 2
		"298110":  "16", // Far Cry 4
		"20920":   "16", // The Witcher 2
		"35130":   "16", // Lara Croft and the Guardian of Light
		"55150":   "16", // Warhammer 40,000: Space Marine
		"204450":  "16", // Call of Juarez: Gunslinger
		"15620":   "8",  // Dawn of War II
		"20570":   "8",  // Dawn of War II - Chaos Rising
		"56400":   "8",  // Dawn of War II - Retribution
		"618970":  "4",  // Outcast - Second Contact
		"10150":   "8",  // Prototype
		"2229830": "1",  // Command & Conquer
		"259170":  "8",  // Alone in the Dark (2008)
		"11440":   "4",  // DiRT
		"316260":  "16", // Disney Universe
		"286810":  "30", // Hard Truck Apocalypse
		"70000":   "28", // Dino D-Day
		"115320":  "8",  // Prototype 2
		"65540":   "16", // Gothic 1 Classic
		"1038250": "P",  // DIRT 5
	}

	OpenSSLIA32CapGameIDs = []string{
		"661920", "558260", "386360", "487720", "879420", "649950", "1150080", "463150",
		"420290", "1092660", "1052070", "399810", "967390", "968870", "544920", "1055610",
		"682990", "551770", "392110", "447020", "834280", "890880", "433530", "521890",
		"783170", "1195460", "1029890", "535850", "711750", "882020", "824280", "775900",
		"415200", "748360", "1058450", "556180", "561600", "798290", "366870", "485030",
		"469610", "759740", "1342260", "425670", "1096570", "492230", "996580", "437630",
		"442780", "433100", "406970", "451520", "1237970", "1051200", "285190", "1133320",
		"522020",
	}

	DDrawNativeGameIDs = []string{
		"500810",  // Arcanum
		"4249100", // Resident Evil (1996)
		"4249110", // Resident Evil 2 (1998)
		"4249130", // Dino Crisis
		"4249150", // Breath of Fire IV
	}

	LimitRes16GameIDs = []string{
		"39540", // SpellForce: Platinum Edition
	}

	LimitRes32GameIDs = []string{
		"524220", // NieR: Automata
		"814380", // Sekiro: Shadows Die Twice
		"374320", // DARK SOULS III
		"357190", // Ultimate Marvel vs Capcom 3
		"730830", // Escape from Monkey Island
		"229480", // Dungeons & Dragons: Chronicles of Mystara
	}

	SpoofSteamInputGameIDs = []string{
		"939960", // Far Cry New Dawn
		"250900", // The Binding of Isaac: Rebirth
		"297860", // Split/Second
	}

	Wow64GameIDs = []string{
		"747920",
		"4005300",
	}

	LimitAddrSpaceAppIDs = []string{
		"1282270",
		"2963870",
		"4212480",
	}

	CodSteamExeGameIDs = []string{
		"311210",  // CoD: Black Ops 3
		"1985810", // CoD: Black Ops Cold War
		"1549250", // Undecember
	}
)

// LookupCPULimit returns the default CPU topology limit for appid, if any.
func LookupCPULimit(appid string) (string, bool) {
	v, ok := DefaultCPULimits[appid]
	return v, ok
}

// DefaultBuiltinDLLCopy is the comma-separated glob list of builtin DLLs copied into prefixes.
const DefaultBuiltinDLLCopy = "d3dcompiler_*.dll," +
	"d3dcsx*.dll," +
	"d3dx*.dll," +
	"dx8vb.dll," +
	"x3daudio*.dll," +
	"xactengine*.dll," +
	"xapofx*.dll," +
	"xaudio*.dll," +
	"xinput*.dll," +
	"atl1*.dll," +
	"atl.dll," +
	"concrt*.dll," +
	"msvcp1*.dll," +
	"msvcrt*.dll," +
	"msvcp7*.dll," +
	"msvcp6*.dll," +
	"msvcp_win.dll," +
	"msvcr1*.dll," +
	"msvcrt*.dll," +
	"msvcr7*.dll," +
	"vcamp1*.dll," +
	"vcomp1*.dll," +
	"vccorlib1*.dll," +
	"vcruntime1*.dll," +
	"ucrtbase.dll," +
	"comctl32.dll," +
	"ntdll.dll," +
	"vulkan-1.dll," +
	"ir50_32.dll"
