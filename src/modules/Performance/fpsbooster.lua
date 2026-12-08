['Render/FPSBooster']=(function()
local bb=ar.Rep
local bc=au
local bd
local UIS=game:GetService('UserInputService')
local Stats=game:GetService('Stats')
local bw,bx,by,bz={},{},{},{}
local bK=0
local bL={ParticleEmitter=true,Trail=true,Beam=true,Smoke=true,Fire=true,Sparkles=true}
local fog_saved,tex_saved,mesh_saved,res_saved,terrain_saved,eager_saved
local sky_saved,quality_saved,tech_saved,water_saved,diffuse_saved
local shadow_soft_saved,wind_saved
local base_blur,current_blur=70,70
local applied_tex,applied_mesh,applied_res=-1,-1,-1
local trailing_tex=nil
local fps_smoothed=60
local frame_ms=16.7
local ping_val=0
local frames_window,time_window=0,0
local stats_conn=nil
local stats_gui,stats_label
local adaptive_on=true
local adaptive_last=0
local local_char=nil
local focus_conn,lost_conn
local saved_res_focus=nil
local sweep_done=false

local function Override(o,p,v)
    local c=by[o]
    if not c then c={} by[o]=c o.Destroying:Once(function() by[o]=nil end) end
    if c[p]==nil then c[p]=o[p] end
    o[p]=v
end

local function Pin(o,p,v)
    if by[o] and by[o][p]~=nil then return end
    Override(o,p,v)
    bd:Clean(o:GetPropertyChangedSignal(p):Connect(function()
        if o[p]~=v and by[o] then by[o][p]=o[p] o[p]=v end
    end))
end

local function Scan(o)
    if local_char and o:IsDescendantOf(local_char) then return end
    if bL[o.ClassName] and not (o.Parent and o.Parent.Name=='ProjectileTargeting') then
        Override(o,'Enabled',false)
    end
    if o:IsA('Light') then Override(o,'Enabled',false)
    elseif o:IsA('BasePart') and o.Reflectance>0 then Override(o,'Reflectance',0)
    elseif o:IsA('SurfaceAppearance') then Override(o,'Enabled',false) end
end

local function Sweep(gen)
    local t=os.clock()
    local q={w}
    repeat
        local o=table.remove(q)
        for _,ch in o:GetChildren() do
            Scan(ch)
            table.insert(q,ch)
            if os.clock()-t>0.002 then
                task.wait()
                if bK~=gen then return end
                t=os.clock()
            end
        end
    until #q==0
    if bK==gen then
        sweep_done=true
        pcall(function() collectgarbage('collect') end)
    end
end

local function StripEffect(o)
    if bz[o]~=nil or table.find(bb.Ui.Roots,o) then return end
    if o:IsA('PostEffect') then bz[o]=o.Enabled o.Enabled=false
    elseif o:IsA('Atmosphere') then bz[o]=o.Density o.Density=0 end
end

local function Strip(_,p,c)
    if p and c:IsA('Accessory') and not aY.Instances.Items[c.Name]
        and not c:GetAttribute('ArmorSlot') and not c:GetAttribute('IsBackpack')
        and not c:GetAttribute('NoArmorHide') then
        for _,s in c:GetDescendants() do
            if s:IsA('BasePart') then Override(s,'LocalTransparencyModifier',1) end
        end
    end
end

local function Watch(m,p)
    if bx[m] then return end
    for _,c in m:GetChildren() do Strip(m,p,c) end
    bx[m]=m.ChildAdded:Connect(function(c)
        task.defer(function() if bd.Enabled and c.Parent==m then Strip(m,p,c) end end)
    end)
end

local function Unwatch(m)
    if bx[m] then bx[m]:Disconnect() bx[m]=nil end
    for k,v in bw do if v==m then bw[k]=nil end end
end

local function Follow(plr)
    if plr==M.LocalPlayer then return end
    bd:Clean(plr.CharacterAdded:Connect(function(c) Watch(c,true) end))
    bd:Clean(plr.CharacterRemoving:Connect(Unwatch))
    if plr.Character then Watch(plr.Character,true) end
end

local function applyResOnly(v)
    local res=math.floor((1.0-(v/100)*0.6)*20+0.5)/20
    if res~=applied_res then
        pcall(function() settings().Rendering.ResolutionScale=res end)
        applied_res=res
    end
end

local function applyTextureOnly(v)
    local t=v/100
    local tex=math.floor(3*(1-t)+0.5)
    if tex<0 then tex=0 end if tex>3 then tex=3 end
    if tex~=applied_tex then
        pcall(function() settings().Rendering.TextureQuality=tex end)
        applied_tex=tex
    end
    if tex~=applied_mesh then
        pcall(function() settings().Rendering.MeshLOD=tex end)
        applied_mesh=tex
    end
end

local function setBlur(v)
    local stepped=math.floor(v/5+0.5)*5
    applyResOnly(stepped)
    if trailing_tex then pcall(function() task.cancel(trailing_tex) end) end
    trailing_tex=task.delay(0.25,function()
        applyTextureOnly(stepped)
        trailing_tex=nil
    end)
end

local function restoreBlur()
    if trailing_tex then pcall(function() task.cancel(trailing_tex) end) trailing_tex=nil end
    pcall(function()
        if tex_saved then settings().Rendering.TextureQuality=tex_saved end
        if mesh_saved then settings().Rendering.MeshLOD=mesh_saved end
        if res_saved then settings().Rendering.ResolutionScale=res_saved end
    end)
    tex_saved=nil mesh_saved=nil res_saved=nil
    applied_tex=-1 applied_mesh=-1 applied_res=-1
end

local function onFocusLost()
    if not bd or not bd.Enabled then return end
    saved_res_focus=applied_res
    pcall(function() settings().Rendering.ResolutionScale=0.1 end)
end

local function onFocusGained()
    if not bd or not bd.Enabled then return end
    if saved_res_focus then
        pcall(function() settings().Rendering.ResolutionScale=saved_res_focus end)
        applied_res=saved_res_focus
        saved_res_focus=nil
    end
end

local function buildStats()
    if stats_gui then return end
    local pg=M.LocalPlayer:FindFirstChildOfClass('PlayerGui')
    if not pg then return end
    local sg=Instance.new('ScreenGui')
    sg.Name='FPSBoosterStats' sg.ResetOnSpawn=false sg.DisplayOrder=100 sg.IgnoreGuiInset=true
    sg.Parent=pg
    local lbl=Instance.new('TextLabel')
    lbl.Size=UDim2.fromOffset(320,20)
    lbl.Position=UDim2.new(0.5,-160,0,6)
    lbl.BackgroundColor3=Color3.new(0,0,0) lbl.BackgroundTransparency=0.45
    lbl.TextColor3=Color3.fromRGB(180,255,180)
    lbl.TextSize=13 lbl.Font=Enum.Font.Code
    lbl.Text='FPS ---'
    lbl.Parent=sg
    local c=Instance.new('UICorner') c.CornerRadius=UDim.new(0,4) c.Parent=lbl
    stats_gui=sg stats_label=lbl
end

local function destroyStats()
    if stats_gui then pcall(function() stats_gui:Destroy() end) end
    stats_gui=nil stats_label=nil
end

local function tryAdaptive()
    if not adaptive_on then return end
    if not bd or not bd.Enabled then return end
    local now=os.clock()
    if now-adaptive_last<1.5 then return end
    if fps_smoothed<55 and applied_res>0.45 then
        adaptive_last=now
        local new_res=math.max(0.4,applied_res-0.05)
        pcall(function() settings().Rendering.ResolutionScale=new_res end)
        applied_res=new_res
    elseif fps_smoothed>140 and applied_res<1.0 then
        adaptive_last=now
        local new_res=math.min(1.0,applied_res+0.03)
        pcall(function() settings().Rendering.ResolutionScale=new_res end)
        applied_res=new_res
    end
end

local function startStats()
    if stats_conn then return end
    buildStats()
    stats_conn=game:GetService('RunService').Heartbeat:Connect(function(dt)
        frames_window+=1 time_window+=dt
        if time_window>=0.5 then
            local new_fps=frames_window/time_window
            fps_smoothed=fps_smoothed*0.7+new_fps*0.3
            frame_ms=(time_window/frames_window)*1000
            frames_window=0 time_window=0
            pcall(function()
                local item=Stats.Network.ServerStatsItem['Data Ping']
                if item then ping_val=item:GetValue() end
            end)
            if stats_label then
                stats_label.Text=string.format('FPS %d | %.1fms | Ping %dms',
                    math.floor(fps_smoothed),frame_ms,math.floor(ping_val))
            end
            tryAdaptive()
        end
    end)
end

local function stopStats()
    if stats_conn then stats_conn:Disconnect() stats_conn=nil end
    destroyStats()
end

local function applyFpsCap(on)
    if not setfpscap then
        if on and bb.notify and bb.notify.warn then
            bb.notify.warn('FPSBooster','setfpscap 미지원 — 외부 unlocker 필요')
        end
        return
    end
    pcall(function() setfpscap(on and 9999 or 240) end)
end

local function applyFog(on)
    if on then
        if not fog_saved then fog_saved={End=M.Lighting.FogEnd,Start=M.Lighting.FogStart} end
        M.Lighting.FogEnd=0 M.Lighting.FogStart=0
    elseif fog_saved then
        M.Lighting.FogEnd=fog_saved.End M.Lighting.FogStart=fog_saved.Start fog_saved=nil
    end
end

local function applyGraySky(on)
    if on then
        if sky_saved then return end
        local sky=M.Lighting:FindFirstChildOfClass('Sky')
        sky_saved={sky=sky,ambient=M.Lighting.Ambient,outdoor=M.Lighting.OutdoorAmbient,
            props=sky and {CelestialBodiesShown=sky.CelestialBodiesShown,StarCount=sky.StarCount,
                SunAngularSize=sky.SunAngularSize,MoonAngularSize=sky.MoonAngularSize} or nil}
        if sky then
            pcall(function()
                sky.CelestialBodiesShown=false sky.StarCount=0
                sky.SunAngularSize=0 sky.MoonAngularSize=0
            end)
        end
        M.Lighting.Ambient=Color3.fromRGB(100,100,100)
        M.Lighting.OutdoorAmbient=Color3.fromRGB(100,100,100)
    elseif sky_saved then
        if sky_saved.sky and sky_saved.sky.Parent and sky_saved.props then
            local s,p=sky_saved.sky,sky_saved.props
            pcall(function()
                s.CelestialBodiesShown=p.CelestialBodiesShown s.StarCount=p.StarCount
                s.SunAngularSize=p.SunAngularSize s.MoonAngularSize=p.MoonAngularSize
            end)
        end
        M.Lighting.Ambient=sky_saved.ambient M.Lighting.OutdoorAmbient=sky_saved.outdoor
        sky_saved=nil
    end
end

local function applyAll(gen)
    sweep_done=false
    local_char=M.LocalPlayer.Character
    bd:Clean(M.LocalPlayer.CharacterAdded:Connect(function(c) local_char=c end))
    bd:Clean(M.LocalPlayer.CharacterRemoving:Connect(function() local_char=nil end))

    pcall(function()
        tex_saved=settings().Rendering.TextureQuality
        mesh_saved=settings().Rendering.MeshLOD
        res_saved=settings().Rendering.ResolutionScale
    end)
    applyFpsCap(true)
    applyFog(true)
    applyGraySky(true)
    current_blur=base_blur
    applyResOnly(current_blur)
    applyTextureOnly(current_blur)

    pcall(function() quality_saved=settings().Rendering.QualityLevel end)
    pcall(function() settings().Rendering.QualityLevel=Enum.QualityLevel.Level01 end)
    pcall(function() terrain_saved=settings().Rendering.TerrainQuality settings().Rendering.TerrainQuality=0 end)
    pcall(function() eager_saved=settings().Rendering.EagerBulkExecution settings().Rendering.EagerBulkExecution=true end)
    pcall(function() diffuse_saved=M.Lighting.EnvironmentDiffuseScale M.Lighting.EnvironmentDiffuseScale=0 end)
    pcall(function() shadow_soft_saved=M.Lighting.ShadowSoftness M.Lighting.ShadowSoftness=0 end)
    pcall(function() wind_saved=w.GlobalWind w.GlobalWind=Vector3.zero end)
    pcall(function() settings().Network.IncomingReplicationLag=0 end)

    Pin(M.Lighting,'GlobalShadows',false)
    Pin(M.Lighting,'EnvironmentSpecularScale',0)
    bd:Clean(M.Lighting:GetPropertyChangedSignal('Technology'):Connect(function()
        if bd.Enabled and M.Lighting.Technology~=Enum.Technology.Compatibility then
            pcall(function() M.Lighting.Technology=Enum.Technology.Compatibility end)
        end
    end))
    bd:Clean(M.Lighting:GetPropertyChangedSignal('FogEnd'):Connect(function()
        if bd.Enabled and M.Lighting.FogEnd~=0 then M.Lighting.FogEnd=0 end
    end))
    bd:Clean(M.Lighting:GetPropertyChangedSignal('FogStart'):Connect(function()
        if bd.Enabled and M.Lighting.FogStart~=0 then M.Lighting.FogStart=0 end
    end))

    for _,ch in M.Lighting:GetChildren() do StripEffect(ch) end
    bd:Clean(M.Lighting.ChildAdded:Connect(function(c)
        task.defer(function() if bd.Enabled then StripEffect(c) end end)
    end))

    water_saved={Size=w.Terrain.WaterWaveSize,Speed=w.Terrain.WaterWaveSpeed,
        Reflectance=w.Terrain.WaterReflectance,Transparency=w.Terrain.WaterTransparency}
    w.Terrain.WaterWaveSize=0 w.Terrain.WaterWaveSpeed=0
    w.Terrain.WaterReflectance=0 w.Terrain.WaterTransparency=1

    pcall(function() tech_saved=M.Lighting.Technology M.Lighting.Technology=Enum.Technology.Compatibility end)

    bd:Clean(w.DescendantAdded:Connect(Scan))
    bd:Clean(M.Players.PlayerAdded:Connect(Follow))
    for _,plr in M.Players:GetPlayers() do Follow(plr) end
    for _,ent in ay.Entities do
        if ent.NPC and ent.Character then Watch(ent.Character,false) end
    end

    if w:FindFirstChild('Clouds') then
        bw[w.Clouds]=w.Clouds.Parent w.Clouds.Parent=nil
    end

    startStats()
    task.defer(function()
        if bK~=gen then return end
        task.spawn(Sweep,gen)
    end)

    focus_conn=UIS.WindowFocused:Connect(onFocusGained)
    lost_conn=UIS.WindowFocusReleased:Connect(onFocusLost)
end

local function restoreAll()
    if focus_conn then focus_conn:Disconnect() focus_conn=nil end
    if lost_conn then lost_conn:Disconnect() lost_conn=nil end
    if saved_res_focus then
        pcall(function() settings().Rendering.ResolutionScale=saved_res_focus end)
        saved_res_focus=nil
    end
    for o,s in bz do
        if o.Parent then
            if o:IsA('Atmosphere') then o.Density=s else o.Enabled=s end
        end
    end
    table.clear(bz)
    for o,c in by do
        if o.Parent then for k,v in c do o[k]=v end end
    end
    table.clear(by)
    if water_saved then
        w.Terrain.WaterWaveSize=water_saved.Size w.Terrain.WaterWaveSpeed=water_saved.Speed
        w.Terrain.WaterReflectance=water_saved.Reflectance w.Terrain.WaterTransparency=water_saved.Transparency
        water_saved=nil
    end
    for _,conn in bx do conn:Disconnect() end
    table.clear(bx)
    for o,p in bw do if p.Parent then o.Parent=p end end
    table.clear(bw)
    pcall(function()
        if quality_saved then settings().Rendering.QualityLevel=quality_saved end
        if terrain_saved then settings().Rendering.TerrainQuality=terrain_saved end
        if eager_saved~=nil then settings().Rendering.EagerBulkExecution=eager_saved end
    end)
    quality_saved=nil terrain_saved=nil eager_saved=nil
    pcall(function()
        if diffuse_saved then M.Lighting.EnvironmentDiffuseScale=diffuse_saved end
        if shadow_soft_saved then M.Lighting.ShadowSoftness=shadow_soft_saved end
    end)
    diffuse_saved=nil shadow_soft_saved=nil
    pcall(function() if wind_saved then w.GlobalWind=wind_saved end end)
    wind_saved=nil
    if tech_saved then M.Lighting.Technology=tech_saved tech_saved=nil end
    applyFpsCap(false)
    applyFog(false)
    applyGraySky(false)
    restoreBlur()
    stopStats()
end

bd=bb.Categories.Render:CreateModule{
    Name='FPSBooster',
    Function=function(on)
        bK+=1
        local gen=bK
        if on then applyAll(gen) else restoreAll() end
    end,
    Tooltip=[[All FPS optimizations in one click.
Live stats overlay (FPS/frame-ms/ping).
Auto-throttles when window loses focus.
Adaptive resolution under load (55fps threshold).
Game logic (materials, physics, remotes) untouched.]]
}

bd:CreateSlider{
    Name='Blur intensity', Min=0, Max=100, Default=70, Decimal=0,
    Function=function(v)
        base_blur=v
        if bd and bd.Enabled then
            current_blur=v
            setBlur(v)
        end
    end,
    Tooltip=[[Texture + mesh + resolution blur.
Drag is instant (resolution only), texture reload deferred 250ms.
0 = sharp, 100 = engine max (Res 0.4, Tex 0, MeshLOD 0).]]
}

bd:CreateToggle{
    Name='Adaptive quality', Default=true,
    Function=function(v) adaptive_on=v end,
    Tooltip=[[Adjusts ResolutionScale only (never fights your blur slider).
Below 55fps → down (floor 0.4). Above 140fps → up (ceiling 1.0).
1.5s cooldown between changes.]]
}
end)(),
