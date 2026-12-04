--!nocheck








export type Vec2 = { x: number, y: number }
export type Vec3 = { x: number, y: number, z: number }
export type CFrameLike = typeof(CFrame.new())
export type Color = { hue: number, sat: number, value: number, opacity: number }
export type Seconds = number
export type Studs = number
export type Degrees = number
export type Radians = number
export type KeyCodeName = string







export type ExecutorCapabilities = {
    full_debug: boolean,       
    newcclosure: boolean,
    getcustomasset: boolean,
    getgenv: boolean,
    isfile: boolean,
    readfile: boolean,
    writefile: boolean,
    makefolder: boolean,
    listfiles: boolean,
    delfile: boolean,
    isfolder: boolean,
    identifyexecutor: boolean,
    getthreadidentity: boolean,
    setthreadidentity: boolean,
    cloneref: boolean,
    mousemoverel: boolean,
    checkcaller: boolean,
    isnetworkowner: boolean,
    queue_on_teleport: boolean,
    drawing: boolean,           
    executor_name: string,
}







export type Service = {
    name: string,
    dependencies: { string },
    start: (() -> ())?,
    stop: (() -> ())?,
    
    state: "pending" | "starting" | "running" | "stopped" | "failed"?,
    error: string?,
}

export type BootReportEntry = {
    name: string,
    ok: boolean,
    detail: string,
    elapsed_ms: number,
}

export type BootReport = {
    started_at: Seconds,
    finished_at: Seconds,
    entries: { BootReportEntry },
}





export type NotifyKind = "alert" | "success" | "warning" | "info"





export type ConfigValue = boolean | number | string | { any } | nil

export type ConfigDocument = {
    format_version: number,
    name: string,
    place_id: number,
    values: { [string]: ConfigValue },
}





export type InventoryItem = {
    itemType: string,
    amount: number,
    tool: Instance?,
    itemSkin: string?,
}

export type InventorySlot = {
    tool: Instance?,
    toolType: "sword" | "block" | "bow" | "tool" | "projectile" | "other" | "none",
    amount: number,
}

export type PlayerInventory = {
    items: { InventoryItem },
    armor: { [string]: InventoryItem },
    hand: InventorySlot?,
}

export type GameState = {
    match_state: number,           
    queue_type: string,
    equipped_kit: string,
    my_team: number,               
    in_match: boolean,
}

export type StoreSnapshot = {
    inventory: PlayerInventory,
    hand: InventorySlot?,
    tools: { [string]: InventoryItem? },
    inventories: { [Player]: PlayerInventory },
    game: GameState,
    ping: { incoming: number, total: number },
}





export type TargetSort = "Distance" | "Damage" | "Health" | "Angle"

export type EntityFlags = {
    players: boolean,
    npcs: boolean,
    walls: boolean,      
    invisible: boolean,  
}

export type EntityQuery = {
    origin: Vector3,
    range: Studs,
    part: "RootPart" | "Head",
    flags: EntityFlags,
    sort: TargetSort,
    limit: number?,      
}


export type WorldBox = {
    min: Vector3,
    max: Vector3,
    center: Vector3,
}

export type Entity = {
    id: number,
    character: Model,
    root: BasePart,
    head: BasePart,
    humanoid: Humanoid,
    player: Player?,
    is_npc: boolean,
    is_local: boolean,
    team: number,
    targetable: boolean,
    
    root_position: Vector3,
    velocity: Vector3,
    health: number,
    max_health: number,
    alive: boolean,
    land_tick: number,   
    
    
    
    smooth_velocity: Vector3,
    acceleration: Vector3,    
    in_air: boolean,          
    ground_y: number,
    jump_impulse: number,
    holding_jump: boolean,
    _was_grounded: boolean,
    _last_land_clock: number,
    _last_refresh_clock: number,
    _prev_velocity: Vector3,
    
    box: WorldBox,
    box_age: number,
    box_dirty: boolean,
}


export type EntityService = {
	ready: boolean,
	list: { Entity },
	by_character: { [Model]: Entity },
	by_player: { [Player]: Entity },
	local_entity: Entity?,
	is_alive: boolean,
	sorts: { [TargetSort]: (a: Entity, b: Entity) -> boolean },
	query: (self: any, opts: any) -> { Entity },
	single: (self: any, opts: any) -> Entity?,
	dirty_box: (self: any, ent: Entity) -> (),
	start: (self: any) -> (),
	stop: (self: any) -> (),
}





export type BallisticInput = {
    origin: Vec3,
    muzzle_velocity: number,
    gravity: number,            
    target_position: Vec3,
    target_velocity: Vec3,
    extra_gravity: number?,     
    max_time: number?,          
    prefer_high: boolean?,      
    
    target_acceleration: Vec3?, 
    target_in_air: boolean?,    
    target_ground_y: number?,   
    target_jump_impulse: number?, 
    target_holding_jump: boolean?, 
    aim_height: number?,        
}

export type BallisticSolution = {
    direction: Vec3,            
    velocity: Vec3,             
    impact: Vec3,               
    time: number,               
    valid: boolean,
}





export type DrawPrimitive = any

export type DrawableKind = "Square" | "Line" | "Text" | "Circle" | "Triangle" | "Quad"

export type DrawObject = {
    kind: DrawableKind,
    object: DrawPrimitive,
    active: boolean,
}

export type ScreenBox = {
    x: number,
    y: number,
    w: number,
    h: number,
    on_screen: boolean,
}

export type IconRequest = {
    asset: string,
    position: Vec2,     
    size: number,
    order: number,
}





export type EventBus = {
    connect: (self: EventBus, name: string, callback: (...any) -> ()) -> () -> (),
    fire: (self: EventBus, name: string, ...any) -> (),
}








export type OptionHandle = {
    Name: string,
    Enabled: boolean?,
    Value: any,
    Object: Instance?,
    SetValue: (self: OptionHandle, value: any) -> (),
    Toggle: (self: OptionHandle) -> (),
    Save: (self: OptionHandle, tab: { [string]: any }) -> (),
    Load: (self: OptionHandle, tab: { [string]: any }) -> (),
    [string]: any,
}

export type ModuleHandle = {
	Name: string,
	Category: string,
	Enabled: boolean,
	Options: { [string]: OptionHandle },
	Bind: { string },
	Toggle: (self: ModuleHandle, multiple: boolean?) -> (),
	SetBind: (self: ModuleHandle, keys: { string }, fromMouse: boolean?) -> (),
	Clean: (self: ModuleHandle, cleanup: any) -> (),
	Object: Instance?,
	Children: Instance?,
	Connections: { { Disconnect: () -> () } },
	
	CreateToggle: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateSlider: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateTwoSlider: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateDropdown: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateColorSlider: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateTextBox: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateTextList: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateButton: (self: ModuleHandle, settings: any) -> OptionHandle,
	CreateTargets: (self: ModuleHandle, settings: any) -> OptionHandle,
}

export type ModuleFactory = (Advance: any, handle: ModuleHandle) -> ((enabled: boolean) -> ())?


-- Type reference file. Type aliases are compile-time and are not imported at runtime.
