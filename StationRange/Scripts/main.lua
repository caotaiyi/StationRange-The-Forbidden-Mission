-- StationRange 0.8.6 | Ready or Not Steam 27084019 | UE4SS 4
-- All gameplay work happens on the authoritative game thread in the station.
-- Vanilla clients receive only the stock actor, replicated properties and stock RPCs.
local U = require("UEHelpers")
local RON = "/Script/ReadyOrNot."
local CHAR = RON.."ReadyOrNotCharacter"
local PLAYER = RON.."PlayerCharacter"
local MONTAGES = "/Game/ReadyOrNot/Animations/TP/death/montages/"
local S, hooks, warnings = nil, {}, {}
local function log(v) print("[StationRange 0.8.6] "..tostring(v).."\n") end
local function attempt(tag, fn)
    local ok,v = pcall(fn)
    if ok then return v end
    if not warnings[tag] then warnings[tag]=true; log(tag.." failed "..tostring(v)) end
end
local function valid(x) return x~=nil and x:IsValid() end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function name(x) return x:GetFName():ToString() end
local function belongs(a,w) return valid(a) and same(a:GetWorld(),w) end
local function time(w) return U.GetGameplayStatics():GetTimeSeconds(w) end
local function station(w)
    if not valid(w) then return false end
    local n=name(w):lower()
    return n=="ron_station_core" or n:match("^ron_station_dlc%d+_core$")~=nil
        or n=="ron_station_multiplayerlobby" or n=="ron_station_lobbygamemode"
end
local function host(w,pc,p)
    return station(w) and belongs(pc,w) and pc:IsLocalPlayerController()
        and belongs(p,w) and same(pc.Pawn,p) and p:IsA(PLAYER)
        and p:IsLocallyControlled() and p:HasAuthority()
        and valid(U.GetGameplayStatics():GetGameMode(w))
end
local function activeWorld()
    local g=U.GetGameplayStatics()
    local viewport=U.GetGameViewportClient()
    local w=valid(viewport) and attempt("viewport world",function() return viewport:GetWorld() end) or nil
    if not valid(w) then w=U.GetWorld() end
    if station(w) then return w end
end
local function current()
    local g=U.GetGameplayStatics()
    local w=activeWorld()
    if not w then return end
    local pc=g:GetPlayerController(w,0)
    local p=valid(pc) and pc.Pawn
    if not host(w,pc,p) then log("Inactive. Local host authority required"); return end
    return w,pc,p
end
local function unwrap(x)
    if type(x)=="userdata" and x:type()=="RemoteUnrealParam" then return x:get() end
    return x
end
local function getActors(w,path)
    local cls=StaticFindObject(path)
    if not valid(cls) then return {} end
    local raw,items={},{}
    U.GetGameplayStatics():GetAllActorsOfClass(w,cls,raw)
    for _,v in ipairs(raw) do
        local a=unwrap(v)
        if valid(a) then items[#items+1]=a end
    end
    return items
end
-- GetWorld on a placed station actor can return the streamed LobbyGameMode
-- sublevel. Only accept those actors through the current world's own query.
local function npc(a,w)
    if not valid(a) or not station(w) or not a:HasAuthority() or a.bTearOff==true then return false end
    if a:IsA("/Script/Engine.Pawn") then
        if a:IsPlayerControlled() or valid(a.PlayerState) then return false end
        local ctrl=a:GetController()
        if valid(ctrl) and ctrl:IsA("/Script/Engine.PlayerController") then return false end
    end
    return true
end
local function load(path)
    local o=StaticFindObject(path)
    if not valid(o) then
        attempt("load "..path,function() LoadAsset(path) end)
        o=StaticFindObject(path)
    end
    if not valid(o) then
        attempt("package "..path,function() LoadAsset(path:match("^(.+)%.")) end)
        o=StaticFindObject(path)
    end
    if valid(o) then return o end
end
local function montage(part)
    local n="npc_wp_stand_die_"..part.."_01_Montage"
    local m=load(MONTAGES..n.."."..n)
    if valid(m) and m:IsA("/Script/Engine.AnimMontage") then return m end
end
-- Reflected layouts verified for 27084019. Never change UFunction flags.
local function checkRPC(method,layout,owner)
    local f=StaticFindObject((owner or CHAR)..":"..method)
    if not valid(f) then log("Missing "..method);return false end
    local flags=f:GetFunctionFlags()
    if (flags & 0x4040)~=0x4040 then log("Not NetMulticast "..method);return false end
    local props={}
    f:ForEachProperty(function(p) props[#props+1]=name(p) end)
    local signature=table.concat(props,",")
    log(method.."("..signature..") NetMulticast")
    return signature:lower()==layout:lower()
end
local function capabilities()
    local c={}
    c.death=attempt("death layout",function() return checkRPC("Multicast_PlayDeathAnimation","Montage") end)
    c.rag=attempt("ragdoll layout",function() return checkRPC("Multicast_EnableRagdoll","Duration,bClearBodyVelocities") end)
    c.reset=attempt("reset layout",function() return checkRPC("Multicast_DisableRagdoll","") end)
    c.torso=attempt("torso",function() return montage("torso") end)
    c.head=attempt("head",function() return montage("head") end)
    for _,part in ipairs({"head","torso"}) do
        local n="npc_wp_stand_die_"..part.."_01"
        local path="/Game/ReadyOrNot/Animations/TP/death/"..n.."."..n
        c[part.."Seq"]=attempt("sequence "..part,function() return load(path) end)
    end
    local root="/Game/ReadyOrNot/Assets/Particles/Gore/Blood_Pack_1/FXVillesBloodVFXPack/Particles/"
    for _,n in ipairs({"PS_Blood_Burst_Directional","P_Blood_GoreAndPuff"}) do
        local fx=load(root..n.."."..n)
        if valid(fx) and fx:IsA("/Script/Engine.ParticleSystem") then c[n]=fx end
    end
    c.teamFX=attempt("particle layout",function()
        return checkRPC("Multicast_PlayArmourRelatedEffects","Armour,Particle,AtTransform",PLAYER)
    end)
    return c
end
local function officer(n)
    for _,s in ipairs({"sk_medic_body","sk_protester_","sk_protestor_","station_benjamin_doc_", "station_station_janitor_", "station_janitor_", "national_guard_kit_npc_body",
                       "station_officer_","station_police_officer","streetcop_","detective",
                       "investigator_male","station_riot_body","skinning_swat_body","station_quartermaster_body","chief_galo_alvarez_body","swat_body","swat_u_light","swat_u_heavy","policeofficer_"}) do
        if n:find(s,1,true) then return true end
    end
    return false
end
local bones={{"head",14},{"neck",12},{"neck_01",12},{"spine",19},{"spine_01",19},
    {"spine_02",20},{"spine_03",21},{"spine_1",19},{"spine_2",20},{"spine_3",21},
    {"pelvis",19},{"clavicle_LE",12},{"clavicle_RI",12},{"upperarm_LE",10},{"upperarm_RI",10},
    {"thigh_LE",12},{"thigh_RI",12},{"calf_LE",9},{"calf_RI",10},{"lowerarm_LE",10},{"lowerarm_RI",10},{"hand_LE",8},{"hand_RI",8},{"foot_LE",9},{"foot_RI",9}}
local function inspect(a,class,w,part)
    if not npc(a,w) or a.bHidden==true then return end
    local b,h,proxy
    if part then
        b,h,proxy=a[part[1]],a[part[2]],true
        if not valid(b) or b.bVisible==false or b.bHiddenInGame==true then return end
    elseif class=="BaseTriggerable" or class=="PlayerCharacter" then
        -- Only the station conversation blueprint. Never an ordinary player pawn.
        local key=name(a:GetClass()):lower().." "..name(a):lower()
        if not key:find("bp_character_triggable_",1,true) and not key:find("bp_charactertriggerable_",1,true) then return end
        b,h,proxy=a.BodyMesh,a.HeadMesh,true
        if not valid(b) then b=a.Mesh end
    elseif class=="BasePreviewCharacter" then b,h,proxy=a.BodyMesh,a.HeadMesh,true
    elseif class=="SkeletalMeshActor" then b,proxy=a.SkeletalMeshComponent,true
    elseif class=="SWATCharacter" and a:IsA(CHAR) then b,proxy=a.Mesh,false
    else return end
    if not valid(b) or b.bVisible==false or b.bHiddenInGame==true then return end
    local mesh=b:GetSkeletalMeshAsset()
    if not valid(mesh) then return end
    local id=name(mesh):lower()
    local label=name(a):lower().." "..name(a:GetClass()):lower()
    if not part and not officer(id) and not label:find("triggable_therapist",1,true)
        and not label:find("triggerable_officer_",1,true) and not label:find("triggable_training",1,true) then return end
    local t={meshName=id,actor=a,id=a:GetAddress(),body=b,face=h,proxy=proxy,points={},label=name(a)}
    if part then
        t.part=part
        t.id=b:GetAddress()
        t.label=t.label.."/"..part[1]
    end
    for _,v in ipairs(bones) do
        local bone=FName(v[1])
        if b:DoesSocketExist(bone) then t.points[#t.points+1]={bone,v[2],v[1]=="head"} end
    end
    if valid(h) and not same(h,b) and h:DoesSocketExist(FName("head")) then
        t.points[#t.points+1]={FName("head"),15,true,h}
    end
    if a.GetFullName then t.label=a:GetFullName()..(part and "/"..part[1] or "") end
    if name(w):lower()=="ron_station_dlc05_core" then
        local v=b:GetSocketLocation(t.points[1] and t.points[1][1] or FName("pelvis"))
        t.window=v.X>=-3500 and v.X< -2470 and v.Y>=-2700 and v.Y<=-1480 and v.Z>0 and v.Z<400
        local k=t.label:lower()
        if k:find("prison_art",1,true) or v.Z < -950 then t.zone=4
        elseif k:find("roof_",1,true) or v.Z>1300 then t.zone=3
        elseif v.X < -3400 or k:find("antiriot",1,true) or k:find("arrest_",1,true) or k:find("protest",1,true) then t.zone=2
        else t.zone=1 end
    end
    return t
end
local function scan(s)
    local seen,list,proxies={},{},0
    for _,class in ipairs({"BaseTriggerable","BasePreviewCharacter","SkeletalMeshActor","SWATCharacter","PlayerCharacter"}) do
        local actors=attempt("find "..class,function() return getActors(s.w,(class=="SkeletalMeshActor" and "/Script/Engine." or RON)..class) end) or {}
        for _,a in ipairs(actors) do
            local t=attempt("scan "..class,function() return inspect(a,class,s.w) end)
            if t and #t.points>0 and not seen[t.id] and not s.records[t.id] then
                seen[t.id]=true
                if not s.reported[t.label] then
                    s.reported[t.label]=true
                    log("target "..(t.zone or 1).." "..t.label.." "..name(t.body:GetSkeletalMeshAsset()).." points="..#t.points)
                end
                list[#list+1]=t
                if t.proxy then proxies=proxies+1 end
            end
        end
    end
    if name(s.w):lower()=="ron_station_dlc05_core" then
        local base="/ReadyOrNotDLC5/Level/RoN_Station_DLC_05/Blueprints/"
        local outdoor="/ReadyOrNotDLC5/Animation/TP/WorldActions/Station/Character_Blueprints/"
        local uniform={"BodyMesh","HeadMesh"}
        for _,spec in ipairs({
            {base,"BP_StationDLC05_Medical",{"Character1","Head_Character1"},{"Character2","Head_Character2"}},
            {base,"BP_StationDLC05_Arrest",{"Officer","Officer_Head"},{"Civilian","Civilian_Head"}},
            {base,"BP_StationDLC05_ProtestorFence",{"Protester","Protester_Head"}},
            {outdoor,"BP_DLC5_AntiRiot_Station_01",uniform},
            {outdoor,"BP_Character_Roof_Mark",uniform},
            {outdoor,"BP_Character_Roof_Spotter",uniform}
        }) do
            local path=spec[1]..spec[2].."."..spec[2].."_C"
            for _,a in ipairs(getActors(s.w,path)) do
                for i=3,#spec do
                    local t=attempt("scene "..spec[2],function() return inspect(a,"scene",s.w,spec[i]) end)
                    if t and #t.points>0 and not seen[t.actor:GetAddress()] and not seen[t.id] and not s.records[t.id] and not s.records[t.actor:GetAddress()] then
                        seen[t.id]=true
                        list[#list+1]=t
                        proxies=proxies+1
                        if not s.reported[t.label] then
                            log("scene "..(t.zone or 1).." "..t.label.." points="..#t.points)
                            s.reported[t.label]=true
                        end
                    end
                end
            end
        end
    end
    s.targets=list
    if s.count==#list then return end
    s.count=#list
    log(("station=%s officers=%d direct=%d proxy=%d"):format(name(s.w),#list,#list-proxies,proxies))
end
local function wake(a)
    a.bAlwaysRelevant=true
    if a.bReplicates~=true then a:SetReplicates(true) end
    assert(a.bReplicates==true,"actor did not enable replication")
    a:SetNetDormancy(1) -- DORM_Awake
    a:FlushNetDormancy()
    a:ForceNetUpdate()
end
local function snapshot(a)
    return {hidden=a.bHidden,collision=a:GetActorEnableCollision(),relevant=a.bAlwaysRelevant,
            replicates=a.bReplicates,dormancy=a.NetDormancy}
end
local function restoreSpeech(r)
    for _,v in ipairs(r.speech or {}) do
        if valid(v.box) then attempt("restore speech trigger",function() v.box:SetCollisionEnabled(v.mode) end) end
    end
    r.speech=nil
end
local function restore(s,r)
    restoreSpeech(r)
    local a=r.target.actor
    if r.proxy and npc(r.proxy,s.w) and not valid(r.proxy:GetController()) then
        attempt("remove stand-in",function() r.proxy:K2_DestroyActor() end)
    end
    if not npc(a,s.w) then return end
    if r.phys and valid(r.target.body) then
        local m=r.target.body
        m:SetSimulatePhysics(false)
        m:SetCollisionProfileName(r.phys.profile,true)
        if valid(r.phys.parent) and not same(m:GetAttachParent(),r.phys.parent) then
            m:K2_AttachToComponent(r.phys.parent,r.phys.socket,1,1,1,false)
        end
        m:K2_SetRelativeTransform(r.phys.transform,false,{},true)
        r.phys=nil
    end
    if r.localPose and valid(r.target.body) then
        r.target.body:SetAnimationMode(r.oldMode or 0,true)
        if r.oldMode==0 and valid(r.oldClass) and not valid(r.target.body:GetAnimInstance()) then
            r.target.body:SetAnimClass(r.oldClass)
        end
        if r.oldMode==1 and valid(r.oldAnim) then
            r.target.body:PlayAnimation(r.oldAnim,r.looping==true)
        end
        -- Refresh the idle pose for a few frames even when F10 is pressed off screen.
        ExecuteInGameThreadWithDelay(250,function()
            if not s.epoch.live or (S and S.records[r.target.id]) then return end
            attempt("restore tick",function()
                if valid(r.target.body) then r.target.body.VisibilityBasedAnimTickOption=r.tickOption end
                if valid(r.target.face) and r.faceTick then r.target.face.VisibilityBasedAnimTickOption=r.faceTick end
            end)
        end)
    end
    if r.localPose and not r.hidden and not r.old then return end
    if r.rag and not r.proxy and s.cap.reset then
        attempt("end ragdoll",function() a:Multicast_DisableRagdoll() end)
    end
    local old=r.old
    if not old then return end
    if r.hidden then
        a:SetActorHiddenInGame(old.hidden==true)
        a:SetActorEnableCollision(old.collision)
    end
    a:ForceNetUpdate()
    -- Allow the visible state to replicate before reverting network settings.
    local function finish()
        if not station(s.w) or not npc(a,s.w) then return end
        if S and S.records[r.target.id] and S.records[r.target.id].old then return end
        a.bAlwaysRelevant=old.relevant==true
        if type(old.dormancy)=="number" then a:SetNetDormancy(old.dormancy) end
        if old.replicates==false then a:SetReplicates(false) end
    end
    local epoch=s.epoch
    ExecuteInGameThreadWithDelay(650,function()
        if epoch.live then attempt("restore net",finish) end
    end)
end
local epoch={live=true}
local function pose(s,r,mesh)
    local seq=r.head and s.cap.headSeq or s.cap.torsoSeq
    if not valid(seq) then seq=s.cap.torsoSeq or s.cap.headSeq end
    assert(valid(seq) and valid(mesh),"no death sequence")
    if not r.proxy then
        r.oldMode=attempt("animation mode",function() return mesh:GetAnimationMode() end)
        if r.oldMode==0 and valid(mesh:GetAnimInstance()) then r.oldClass=mesh:GetAnimInstance():GetClass() end
        if r.oldMode==1 then
            r.oldAnim=mesh.AnimationData.AnimToPlay
            r.looping=mesh.AnimationData.bSavedLooping
        end
        r.tickOption=mesh.VisibilityBasedAnimTickOption
        r.localPose=true
        if valid(r.target.face) then
            r.faceTick=r.target.face.VisibilityBasedAnimTickOption
            r.target.face.VisibilityBasedAnimTickOption=0
        end
    end
    mesh.VisibilityBasedAnimTickOption=0
    mesh:PlayAnimation(seq,false)
    r.phase="done"
    log("pose "..r.target.label.." "..name(seq))
end
local function dispatch(s,r)
    local q=r.proxy or r.target.actor
    assert(npc(q,s.w) and q.bReplicates and q:IsA(CHAR) and (not r.proxy or not valid(q:GetController())),"broadcast target lost")
    local m=r.head and s.cap.head or s.cap.torso
    if not valid(m) then m=s.cap.torso end
    local sent=false
    if s.cap.death and valid(m) then
        sent=attempt("death RPC",function()
            q:Multicast_PlayDeathAnimation(m)
            return true
        end)
    end
    if sent then
        local length=attempt("montage duration",function() return m:GetPlayLength() end) or 1.25
        log("RPC invoked death "..r.target.label.." "..name(m))
        if s.cap.rag then
            r.phase="physics";r.due=time(s.w)+math.min(2.5,math.max(0.55,length*0.85))
        else r.phase="done" end
    else
        assert(s.cap.rag,"no supported broadcast")
        r.phase="physics";r.due=time(s.w)
    end
    q:ForceNetUpdate()
end
local function physics(s,r)
    local q=r.proxy or r.target.actor
    assert(npc(q,s.w) and q.bReplicates and q:IsA(CHAR) and (not r.proxy or not valid(q:GetController())),"invalid physics target")
    -- A local animation notify does not prove remote ragdoll. Send once per target.
    q:Multicast_EnableRagdoll(3600.0,true)
    r.rag=true;r.phase="done"
    q:ForceNetUpdate()
    log("RPC invoked ragdoll "..r.target.label)
end
local function rollback(s,r,err)
    log("skipped "..r.target.label.." "..tostring(err))
    attempt("rollback",function() restore(s,r) end)
    local t=r.target
    s.records[t.id]=nil
    if t.proxy and valid(s.cap.torsoSeq) and valid(t.body) and npc(t.actor,s.w) then
        local fallback={target=t,head=r.head}
        if attempt("direct animation",function() pose(s,fallback,t.body);return true end) then
            s.records[t.id]=fallback
        elseif fallback.localPose then
            attempt("rollback animation",function() restore(s,fallback) end)
        end
    end
end
-- Retain the actual mesh and its accessories. Physics begins from the current
-- animated posture (including seated or elevated actors), never a standing reset.
local function original(s,r)
    local t,m=r.target,r.target.body
    local ok=pcall(function()
        if m:IsSimulatingPhysics(FName("None")) then return end
        local state={profile=m:GetCollisionProfileName(),transform=m:GetRelativeTransform(),
                     parent=m:GetAttachParent(),socket=m:GetAttachSocketName()}
        r.phys=state
        m:SetCollisionProfileName(FName("Ragdoll"),true)
        m:SetSimulatePhysics(true)
        assert(m:IsSimulatingPhysics(FName("pelvis")) or m:IsSimulatingPhysics(FName("None")))
        r.phase="done"
    end)
    if ok and r.phys then log("original physics "..t.label);return end
    if r.phys then restore(s,r) end
    pose(s,r,m)
end
-- Server only. Publish existing map components. Never spawn or reskin a pawn.
local function shareBody(s,r)
    local a,m=r.target.actor,r.target.body
    if not r.phys or not m.SetIsReplicated or not same(m:GetOwner(),a) then return end
    s.channels=s.channels or {}
    local id=a:GetAddress()
    local ch=s.channels[id]
    if not ch then
        ch={actor=a,old=snapshot(a),move=a.bReplicateMovement,parts={}}
        s.channels[id]=ch
        wake(a)
    end
    local function share(c)
        if not valid(c) or not same(c:GetOwner(),a) or ch.parts[c:GetAddress()] then return end
        if c.bReplicates==false then
            ch.parts[c:GetAddress()]=c
            c:SetIsReplicated(true)
        end
    end
    share(m)
    share(r.target.face)
    if same(m,a:K2_GetRootComponent()) and ch.move==false then a:SetReplicateMovement(true) end
    a:ForceNetUpdate()
    ch.untilTime=time(s.w)+2.8
    log("original component update requested "..r.target.label)
end
local function releaseChannels(s)
    for id,ch in pairs(s.channels or {}) do
        local a=ch.actor
        if npc(a,s.w) then
            a:ForceNetUpdate()
            ExecuteInGameThreadWithDelay(700,function()
                if not s.epoch.live or not npc(a,s.w) then return end
                if S and S.channels and S.channels[id] then return end
                attempt("reset replication",function()
                    for _,c in pairs(ch.parts) do if valid(c) then c:SetIsReplicated(false) end end
                    if ch.move==false and a.bReplicateMovement then a:SetReplicateMovement(false) end
                    a.bAlwaysRelevant=ch.old.relevant
                    if type(ch.old.dormancy)=="number" then a:SetNetDormancy(ch.old.dormancy) end
                    if not ch.old.replicates then a:SetReplicates(false) end
                end)
            end)
        end
    end
end
local function connected(s)
    return #s.players>1 and not U.GetKismetSystemLibrary():IsStandalone(s.w)
end
local function teamParticle(s,fx,pos,rot,scale)
    if not s.cap.teamFX or not connected(s) then return end
    local source,armour
    for _,p in ipairs(s.players) do
        -- One stale armour reference during a loadout switch must not block
        -- the other replicated player channels.
        local a=attempt("particle source",function()
            if belongs(p,s.w) and p.bReplicates and p:HasAuthority() and not p:IsActorBeingDestroyed()
                and valid(p.InventoryComp) then
                local gear=p.InventoryComp:GetArmour()
                if belongs(gear,s.w) and gear.bReplicates and gear:HasAuthority() and not gear:IsActorBeingDestroyed() then
                    return gear
                end
            end
        end)
        if a then source,armour=p,a;break end
    end
    if not source then return end
    local transform=U.GetKismetMathLibrary():MakeTransform(pos,rot,scale)
    if not transform then return end
    source:Multicast_PlayArmourRelatedEffects(armour,fx,transform)
    if not s.sentFX then log("particle multicast requested, remote view unverified");s.sentFX=true end
    return true
end

local function blood(s,t,head,pos,dir)
    if not pos or not dir then return end
    local yaw=math.deg(math.atan(dir.Y,dir.X))
    local pitch=math.deg(math.asin(math.max(-1,math.min(1,dir.Z))))
    local count=0
    local function emit(fx,k,angle,tilt)
        if valid(fx) then
            if attempt("team blood",function()
                return teamParticle(s,fx,pos,{Pitch=tilt,Yaw=angle,Roll=0},{X=k,Y=k,Z=k})
            end) then count=count+1;return end
            local emitter=U.GetGameplayStatics():SpawnEmitterAtLocation(s.w,fx,pos,
                {Pitch=tilt,Yaw=angle,Roll=0},{X=k,Y=k,Z=k},true,0,true)
            if valid(emitter) then count=count+1 end
        end
    end
    emit(s.cap.PS_Blood_Burst_Directional,head and 1.05 or 0.84,yaw,pitch+10)
    emit(s.cap.P_Blood_GoreAndPuff,head and 0.8 or 0.58,yaw+180,12-pitch)
    if not s.bloodLogged then log("blood emitters="..count);s.bloodLogged=true end
end
local events={Shot_Screams="Character/Vocalizations/",Death_Screams="Character/Vocalizations/",
    Bodyfalls="Surfaces/Impacts/",HM_Body="Surfaces/Impacts/Bullet_Impacts/Hit_Markers/",
    HM_Kill="Surfaces/Impacts/Bullet_Impacts/Hit_Markers/"}
local function sound(s,key,v)
    local audio=StaticFindObject("/Script/FMODStudio.Default__FMODBlueprintStatics")
    local fx=load("/Game/FMOD/Events/"..events[key]..key.."."..key)
    if not valid(audio) or not valid(fx) then error("missing FMOD "..key) end
    local transform={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=v.X,Y=v.Y,Z=v.Z},Scale3D={X=1,Y=1,Z=1}}
    local inst=audio:PlayEventAtLocation(s.w,fx,transform,true)
    if (key=="Death_Screams" or key=="Shot_Screams") and inst then
        attempt("voice volume",function()
            if audio:EventInstanceIsValid(inst) then audio:EventInstanceSetVolume(inst,1.45) end
        end)
    end
    if not s[key] then log("audio event "..key);s[key]=true end
end
local function stopSpeech(r)
    for _,v in ipairs(r.speech or {}) do
        if valid(v.audio) and v.audio:IsPlaying() then v.audio:Stop() end
    end
end
local function silence(s,r)
    local t=r.target
    r.speech={}
    local function add(a,shared)
        for _,path in ipairs({"/Script/FMODStudio.FMODAudioComponent","/Script/Engine.AudioComponent"}) do
            local cls=StaticFindObject(path)
            if valid(cls) and a.K2_GetComponentsByClass then
                local comps=a:K2_GetComponentsByClass(cls)
                for _,item in ipairs(comps or {}) do
                    local function remember()
                    local c=unwrap(item)
                    if not valid(c) then return end
                    if t.part and not shared then
                        local parent=c:GetAttachParent()
                        if not same(parent,t.body) and not same(parent,t.face) then return end
                    end
                    table.insert(r.speech,{audio=c})
                    end
                    remember()
                end
            end
        end
        if not t.part or shared then
            local box=a.TriggerZone
            if box and type(box.IsValid)=="function" and valid(box) and box:IsA("/Script/Engine.PrimitiveComponent") then
                local mode=box:GetCollisionEnabled()
                if mode~=0 then
                    table.insert(r.speech,{box=box,mode=mode})
                    box:SetCollisionEnabled(0)
                end
            end
        end
    end
    attempt("speaker audio",function() add(t.actor,false) end)
    if not t.part then
        local path="/Game/Blueprints/Sound/GlobalConversationTrigger/Sound_GlobalConversationTrigger_BP.Sound_GlobalConversationTrigger_BP_C"
        for _,a in ipairs(getActors(s.w,path)) do
            attempt("conversation owner",function()
                local match=false
                for _,field in ipairs({"AnimatedCharacters","AnimatedCharactersToTrigger"}) do
                    local refs=a[field]
                    local function check(item)
                        local v=unwrap(item)
                        if v and type(v.IsValid)=="function" and type(v.GetAddress)=="function" and same(v,t.actor) then match=true end
                    end
                    if type(refs)=="table" then
                        for _,item in ipairs(refs) do check(item) end
                    elseif type(refs)=="userdata" and type(refs.ForEach)=="function" then
                        refs:ForEach(function(_,item) check(item) end)
                    end
                end
                if match then add(a,true) end
            end)
        end
    end
    stopSpeech(r)
    if not s.speechLogged then log("voice controls "..#r.speech.." "..t.label);s.speechLogged=true end
end
local function feedback(s,r,pos,dir)
    if not pos or not dir then return end
    local m=r.target.body
    if r.phys then
        attempt("impulse",function()
            local bone=FName(r.head and "head" or "spine_03")
            if not m:IsSimulatingPhysics(bone) then bone=FName("pelvis") end
            local k=r.head and 460 or 830
            m:AddImpulseAtLocation({X=dir.X*k,Y=dir.Y*k,Z=dir.Z*k},pos,bone)
            if not s.kick then log("impact impulse");s.kick=true end
        end)
    end
    local now=time(s.w)
    local v=m:GetSocketLocation(FName("pelvis"))
    r.fall={start=now,z=v.Z}
    attempt("hit sound",function() sound(s,r.head and "HM_Kill" or "HM_Body",pos) end)
    -- Keep screams spatial, independent from hit markers and the NPC dialogue.
    local key=r.head and "Death_Screams" or "Shot_Screams"
    local due=math.max(now,s.nextCry or now)
    if due-now<=0.36 then
        s.nextCry=due+0.12
        if due==now then attempt("voice",function() sound(s,key,pos) end)
        else r.cry={at=due,key=key,pos={X=pos.X,Y=pos.Y,Z=pos.Z}} end
    end
end
local function landing(s,r,now)
    local f=r.fall
    if not valid(r.target.body) or now-f.start>2 then r.fall=nil;return end
    local v=r.target.body:GetSocketLocation(FName("pelvis"))
    if now-f.start>0.15 and f.z-v.Z>14 and f.prev and v.Z>=f.prev-1.8 then
        r.fall=nil
        if now>=(s.landAt or 0) then s.landAt=now+0.1;sound(s,"Bodyfalls",v) end
    end
    f.prev=v.Z
end
local function begin(s,t,head,pos,dir,credit)
    if s.records[t.id] or not npc(t.actor,s.w) or not valid(t.body) then return end
    local r={target=t,head=head,phase="waiting",credit=credit}
    s.records[t.id]=r
    s.lastHit=time(s.w)
    s.firstHit=s.firstHit or s.lastHit
    attempt("impact blood",function() blood(s,t,head,pos,dir) end)
    local ok,err=pcall(function()
        if t.proxy then
            original(s,r)
            if connected(s) then attempt("body replication",function() shareBody(s,r) end) end
            return
        end
        r.old=snapshot(t.actor)
        wake(t.actor)
        r.due=time(s.w)+(r.old.replicates and 0 or 0.18)
        log("hit "..t.label..(t.proxy and " proxy" or " direct"))
    end)
    if not ok then rollback(s,r,err) end
    r=s.records[t.id]
    if r then
        attempt("silence",function() silence(s,r) end)
        attempt("feedback",function() feedback(s,r,pos,dir) end)
    end
end
local blank={R=0,G=0,B=0,A=0}
local function locationName(t,pos)
    if pos then
        local x,y=pos.X,pos.Y
        local id=(t.label or ""):lower()
        if t.window then return "玻璃窗口内 · 守卫" end
        if y>4600 then return "证物室货架旁"..(id:match("training_c_13$") and " · 女警员" or id:match("training_c_12$") and " · 男警员" or "") end
        if id:find("dlc05_lobbygamemode.",1,true) and id:match("training_c_5$") then return "地下军械室 · 军需官" end
        if math.abs(x+2540)<340 and math.abs(y+377)<340 then return "大厅前台附近" end
        if math.abs(x+1329)<340 and math.abs(y-803)<400 then return "靶场入口附近" end
        if y< -2500 then return x< -2450 and "简报室附近" or x> -1050 and "医务室附近" or "简报室外办公区" end
        if y>1400 then return "证物室方向办公区" end
        if y< -1300 then return "简报室方向办公区" end
        return x< -1800 and "大厅附近" or "军械室方向走廊"
    end
    local id=(t.label or ""):lower()
    if t.window then return "窗口守卫" end
    if id:find("dlc05_lobbygamemode.",1,true) and id:match("training_c_5$") then return "军需官" end
    if id:find("dlc05_option3.",1,true) then
        if id:match("briefing_0$") then return "里德" end
        if id:match("training_c_12$") then return "男警员" end
        if id:match("training_c_13$") then return "女警员" end
    end
    return "最近"
end
-- Classify only the actual blocker on a ray that already intersects a live station NPC.
-- One query per layer. The game collision and the original props are never modified.
local materials={
    ["sm_arch_port_exterior_window_a"]=1,
    ["sm_arch_port_exterior_window_d"]=1,
    ["sm_barricade_001"]=1,
    ["sm_bindersgroup_01b"]=2,
    ["sm_blinds_01c"]=1,
    ["sm_blinds_01cv2"]=1,
    ["sm_blinds_01cv3"]=1,
    ["sm_club_brokenglass"]=1,
    ["sm_club_gear_duffel_b"]=2,
    ["sm_computermonitor_01a"]=2,
    ["sm_dealer_fence_a"]=1,
    ["sm_dealer_fence_a_curved"]=1,
    ["sm_dealer_fence_a_curved_short"]=1,
    ["sm_dealer_fence_d"]=1,
    ["sm_deploymentbag"]=2,
    ["sm_evidence_boxes_c21"]=2,
    ["sm_fastfood_cojitas_window_b"]=1,
    ["sm_gas_fence_door"]=1,
    ["sm_gas_fence_middle"]=1,
    ["sm_gas_fence_side"]=1,
    ["sm_gas_rail_inner_loop"]=1,
    ["sm_jail_cell_bars_doorway"]=1,
    ["sm_jail_cell_bars_straight"]=1,
    ["sm_jail_cell_door"]=1,
    ["sm_merged_sm_training_prop_sandbag"]=2,
    ["sm_metallicbarrier"]=1,
    ["sm_oldbrickhouse_window_protector_01"]=1,
    ["sm_parking_gate"]=1,
    ["sm_pfs_monitor_a"]=2,
    ["sm_pfs_monitor_b"]=2,
    ["sm_quatermasters"]=2,
    ["sm_station_glass_panel"]=1,
    ["sm_station_glass_panel_top"]=1,
    ["sm_station_hall_window_a"]=1,
    ["sm_station_hall_window_half"]=1,
    ["sm_station_metal_bench"]=2,
    ["sm_station_sandbag"]=2,
    ["sm_station_tickets_booth"]=1,
    ["sm_traffic_metal_barrier_1"]=1,
    ["sm_traffic_plastic_barrier"]=1,
    ["sm_training_prop_sandbag_02"]=2,
    ["sm_training_prop_sandbag_03"]=2,
}
local art={
    ["hotel_cafe_window4"]=1,
    ["hotel_cafe_window_328"]=1,
    ["sm_arch_port_exterior_window_a2"]=1,
    ["sm_arch_port_exterior_window_a3"]=1,
    ["sm_arch_port_exterior_window_a4"]=1,
    ["sm_arch_port_exterior_window_a5"]=1,
    ["sm_arch_port_exterior_window_a_64"]=1,
    ["sm_arch_port_exterior_window_d10"]=1,
    ["sm_arch_port_exterior_window_d11"]=1,
    ["sm_arch_port_exterior_window_d12"]=1,
    ["sm_arch_port_exterior_window_d13"]=1,
    ["sm_arch_port_exterior_window_d14"]=1,
    ["sm_arch_port_exterior_window_d15"]=1,
    ["sm_arch_port_exterior_window_d16"]=1,
    ["sm_arch_port_exterior_window_d17"]=1,
    ["sm_arch_port_exterior_window_d18"]=1,
    ["sm_arch_port_exterior_window_d19"]=1,
    ["sm_arch_port_exterior_window_d20"]=1,
    ["sm_arch_port_exterior_window_d21"]=1,
    ["sm_arch_port_exterior_window_d22"]=1,
    ["sm_arch_port_exterior_window_d23"]=1,
    ["sm_arch_port_exterior_window_d24"]=1,
    ["sm_arch_port_exterior_window_d25"]=1,
    ["sm_arch_port_exterior_window_d26"]=1,
    ["sm_arch_port_exterior_window_d3"]=1,
    ["sm_arch_port_exterior_window_d4"]=1,
    ["sm_arch_port_exterior_window_d5"]=1,
    ["sm_arch_port_exterior_window_d6"]=1,
    ["sm_arch_port_exterior_window_d7"]=1,
    ["sm_arch_port_exterior_window_d8"]=1,
    ["sm_arch_port_exterior_window_d9"]=1,
    ["sm_bindersgroup_01b10"]=2,
    ["sm_bindersgroup_01b11"]=2,
    ["sm_bindersgroup_01b3_255"]=2,
    ["sm_bindersgroup_01b4_114"]=2,
    ["sm_bindersgroup_01b5_507"]=2,
    ["sm_bindersgroup_01b6_45"]=2,
    ["sm_bindersgroup_01b8_80"]=2,
    ["sm_bindersgroup_01b9_84"]=2,
    ["sm_blind_04_222"]=1,
    ["sm_blind_04_272"]=1,
    ["sm_blind_04_278"]=1,
    ["sm_blind_04_279"]=1,
    ["sm_blind_04_280"]=1,
    ["sm_club_gear_duffel_b2_473"]=2,
    ["sm_club_gear_duffel_b3_498"]=2,
    ["sm_club_gear_duffel_b4_330"]=2,
    ["sm_club_gear_duffel_b_456"]=2,
    ["sm_computermonitor_01a2"]=2,
    ["sm_computermonitor_01a_651"]=2,
    ["sm_dealer_fence_a10"]=1,
    ["sm_dealer_fence_a11"]=1,
    ["sm_dealer_fence_a12"]=1,
    ["sm_dealer_fence_a13"]=1,
    ["sm_dealer_fence_a14"]=1,
    ["sm_dealer_fence_a15"]=1,
    ["sm_dealer_fence_a16"]=1,
    ["sm_dealer_fence_a17"]=1,
    ["sm_dealer_fence_a18"]=1,
    ["sm_dealer_fence_a19"]=1,
    ["sm_dealer_fence_a2"]=1,
    ["sm_dealer_fence_a20"]=1,
    ["sm_dealer_fence_a21"]=1,
    ["sm_dealer_fence_a22"]=1,
    ["sm_dealer_fence_a23"]=1,
    ["sm_dealer_fence_a24"]=1,
    ["sm_dealer_fence_a25"]=1,
    ["sm_dealer_fence_a26"]=1,
    ["sm_dealer_fence_a27"]=1,
    ["sm_dealer_fence_a28"]=1,
    ["sm_dealer_fence_a29"]=1,
    ["sm_dealer_fence_a3"]=1,
    ["sm_dealer_fence_a30"]=1,
    ["sm_dealer_fence_a31"]=1,
    ["sm_dealer_fence_a32"]=1,
    ["sm_dealer_fence_a33"]=1,
    ["sm_dealer_fence_a34"]=1,
    ["sm_dealer_fence_a35"]=1,
    ["sm_dealer_fence_a36"]=1,
    ["sm_dealer_fence_a37"]=1,
    ["sm_dealer_fence_a38"]=1,
    ["sm_dealer_fence_a39"]=1,
    ["sm_dealer_fence_a4"]=1,
    ["sm_dealer_fence_a43"]=1,
    ["sm_dealer_fence_a44"]=1,
    ["sm_dealer_fence_a45"]=1,
    ["sm_dealer_fence_a47"]=1,
    ["sm_dealer_fence_a5"]=1,
    ["sm_dealer_fence_a58"]=1,
    ["sm_dealer_fence_a6"]=1,
    ["sm_dealer_fence_a7"]=1,
    ["sm_dealer_fence_a8"]=1,
    ["sm_dealer_fence_a9"]=1,
    ["sm_dealer_fence_a_58"]=1,
    ["sm_fastfood_cojitas_window_b_632"]=1,
    ["sm_gas_rail_inner_loop10"]=1,
    ["sm_gas_rail_inner_loop11"]=1,
    ["sm_gas_rail_inner_loop11_817"]=1,
    ["sm_gas_rail_inner_loop11_818"]=1,
    ["sm_gas_rail_inner_loop2"]=1,
    ["sm_gas_rail_inner_loop3"]=1,
    ["sm_gas_rail_inner_loop3_74"]=1,
    ["sm_gas_rail_inner_loop3_75"]=1,
    ["sm_gas_rail_inner_loop3_76"]=1,
    ["sm_gas_rail_inner_loop3_77"]=1,
    ["sm_gas_rail_inner_loop8"]=1,
    ["sm_gas_rail_inner_loop9"]=1,
    ["sm_gas_rail_inner_loop_4"]=1,
    ["sm_jail_cell_bars_doorway10_495"]=1,
    ["sm_jail_cell_bars_doorway11"]=1,
    ["sm_jail_cell_bars_doorway12"]=1,
    ["sm_jail_cell_bars_doorway27"]=1,
    ["sm_jail_cell_bars_doorway28"]=1,
    ["sm_jail_cell_bars_doorway29"]=1,
    ["sm_jail_cell_bars_doorway30"]=1,
    ["sm_jail_cell_bars_doorway31"]=1,
    ["sm_jail_cell_bars_doorway32"]=1,
    ["sm_jail_cell_bars_doorway33"]=1,
    ["sm_jail_cell_bars_doorway34"]=1,
    ["sm_jail_cell_bars_doorway35"]=1,
    ["sm_jail_cell_bars_doorway36"]=1,
    ["sm_jail_cell_bars_doorway37"]=1,
    ["sm_jail_cell_bars_doorway48"]=1,
    ["sm_jail_cell_bars_doorway49"]=1,
    ["sm_jail_cell_bars_doorway50"]=1,
    ["sm_jail_cell_bars_doorway51"]=1,
    ["sm_merged_sm_training_prop_sandbag_33"]=2,
    ["sm_merged_sm_training_prop_sandbag_40"]=2,
    ["sm_merged_sm_training_prop_sandbag_41"]=2,
    ["sm_merged_sm_training_prop_sandbag_42"]=2,
    ["sm_merged_sm_training_prop_sandbag_43"]=2,
    ["sm_merged_sm_training_prop_sandbag_44"]=2,
    ["sm_merged_sm_training_prop_sandbag_45"]=2,
    ["sm_merged_sm_training_prop_sandbag_46"]=2,
    ["sm_merged_sm_training_prop_sandbag_463"]=2,
    ["sm_merged_sm_training_prop_sandbag_47"]=2,
    ["sm_merged_sm_training_prop_sandbag_59"]=2,
    ["sm_oldbrickhouse_window_protector_2"]=1,
    ["sm_oldbrickhouse_window_protector_3"]=1,
    ["sm_oldbrickhouse_window_protector_4"]=1,
    ["sm_oldbrickhouse_window_protector_5"]=1,
    ["sm_oldbrickhouse_window_protector_6"]=1,
    ["sm_oldbrickhouse_window_protector_7"]=1,
    ["sm_oldbrickhouse_window_protector_8"]=1,
    ["sm_parking_gate_63"]=1,
    ["sm_pfs_monitor_a10_128"]=2,
    ["sm_pfs_monitor_a11_132"]=2,
    ["sm_pfs_monitor_a13_595"]=2,
    ["sm_pfs_monitor_a14_610"]=2,
    ["sm_pfs_monitor_a15_36"]=2,
    ["sm_pfs_monitor_a2_144"]=2,
    ["sm_pfs_monitor_a3_169"]=2,
    ["sm_pfs_monitor_a4_185"]=2,
    ["sm_pfs_monitor_a5"]=2,
    ["sm_pfs_monitor_a6_386"]=2,
    ["sm_pfs_monitor_a7_392"]=2,
    ["sm_pfs_monitor_a8_430"]=2,
    ["sm_pfs_monitor_a9"]=2,
    ["sm_pfs_monitor_a_129"]=2,
    ["sm_pfs_monitor_b2_182"]=2,
    ["sm_pfs_monitor_b3"]=2,
    ["sm_pfs_monitor_b4_410"]=2,
    ["sm_pfs_monitor_b5"]=2,
    ["sm_pfs_monitor_b6_470"]=2,
    ["sm_pfs_monitor_b7_126"]=2,
    ["sm_pfs_monitor_b8_129"]=2,
    ["sm_pfs_monitor_b8_513"]=2,
    ["sm_pfs_monitor_b9_578"]=2,
    ["sm_quatermasters_7"]=2,
    ["sm_station_glass_panel15"]=1,
    ["sm_station_glass_panel16_4"]=1,
    ["sm_station_glass_panel17_24"]=1,
    ["sm_station_glass_panel18_26"]=1,
    ["sm_station_glass_panel19_35"]=1,
    ["sm_station_glass_panel20_36"]=1,
    ["sm_station_glass_panel21"]=1,
    ["sm_station_glass_panel22"]=1,
    ["sm_station_glass_panel26"]=1,
    ["sm_station_glass_panel28"]=1,
    ["sm_station_glass_panel33_93"]=1,
    ["sm_station_glass_panel37"]=1,
    ["sm_station_glass_panel38"]=1,
    ["sm_station_glass_panel38_479"]=1,
    ["sm_station_glass_panel44"]=1,
    ["sm_station_glass_panel45"]=1,
    ["sm_station_glass_panel47"]=1,
    ["sm_station_glass_panel47_478"]=1,
    ["sm_station_glass_panel48"]=1,
    ["sm_station_glass_panel49"]=1,
    ["sm_station_glass_panel50"]=1,
    ["sm_station_glass_panel51"]=1,
    ["sm_station_glass_panel6_250"]=1,
    ["sm_station_glass_panel7"]=1,
    ["sm_station_glass_panel8"]=1,
    ["sm_station_glass_panel9"]=1,
    ["sm_station_glass_panel_top14"]=1,
    ["sm_station_glass_panel_top15"]=1,
    ["sm_station_glass_panel_top16"]=1,
    ["sm_station_glass_panel_top17_23"]=1,
    ["sm_station_glass_panel_top18_25"]=1,
    ["sm_station_glass_panel_top19"]=1,
    ["sm_station_glass_panel_top20"]=1,
    ["sm_station_glass_panel_top21"]=1,
    ["sm_station_glass_panel_top22"]=1,
    ["sm_station_glass_panel_top5_261"]=1,
    ["sm_station_glass_panel_top6"]=1,
    ["sm_station_glass_panel_top7"]=1,
    ["sm_station_hall_window_half2"]=1,
    ["sm_station_hall_window_half_11"]=1,
    ["sm_station_tickets_booth2"]=1,
    ["sm_station_tickets_booth3"]=1,
    ["sm_station_tickets_booth4_18"]=1,
    ["sm_station_tickets_booth_2"]=1,
    ["sm_traffic_metal_barrier_1_135"]=1,
    ["sm_traffic_metal_barrier_1_3"]=1,
    ["sm_traffic_plastic_barrier_111"]=1,
    ["sm_traffic_plastic_barrier_151"]=1,
    ["sm_traffic_plastic_barrier_152"]=1,
    ["sm_traffic_plastic_barrier_18"]=1,
    ["sm_traffic_plastic_barrier_19"]=1,
    ["sm_traffic_plastic_barrier_2"]=1,
    ["sm_traffic_plastic_barrier_222"]=1,
    ["sm_traffic_plastic_barrier_223"]=1,
    ["sm_traffic_plastic_barrier_3"]=1,
    ["sm_traffic_plastic_barrier_330"]=1,
    ["sm_traffic_plastic_barrier_362"]=1,
    ["sm_traffic_plastic_barrier_520"]=1,
    ["sm_traffic_plastic_barrier_553"]=1,
    ["sm_training_prop_sandbag_02_443"]=2,
    ["sm_training_prop_sandbag_03_216"]=2,
    ["sm_training_prop_sandbag_14"]=2,
    ["sm_training_prop_sandbag_16"]=2,
    ["sm_training_prop_sandbag_18"]=2,
    ["sm_training_prop_sandbag_19"]=2,
    ["sm_training_prop_sandbag_21"]=2,
    ["sm_training_prop_sandbag_3"]=2,
    ["sm_training_prop_sandbag_5"]=2,
    ["staticmeshactor_0"]=1,
    ["staticmeshactor_101"]=1,
    ["staticmeshactor_103"]=1,
    ["staticmeshactor_104"]=1,
    ["staticmeshactor_108"]=2,
    ["staticmeshactor_110"]=2,
    ["staticmeshactor_118"]=1,
    ["staticmeshactor_153"]=1,
    ["staticmeshactor_154"]=1,
    ["staticmeshactor_156"]=1,
    ["staticmeshactor_157"]=2,
    ["staticmeshactor_158"]=1,
    ["staticmeshactor_160"]=1,
    ["staticmeshactor_164"]=1,
    ["staticmeshactor_165"]=1,
    ["staticmeshactor_173"]=1,
    ["staticmeshactor_174"]=1,
    ["staticmeshactor_176"]=1,
    ["staticmeshactor_179"]=1,
    ["staticmeshactor_180"]=1,
    ["staticmeshactor_191"]=1,
    ["staticmeshactor_192"]=2,
    ["staticmeshactor_193"]=2,
    ["staticmeshactor_194"]=2,
    ["staticmeshactor_195"]=2,
    ["staticmeshactor_197"]=2,
    ["staticmeshactor_199"]=2,
    ["staticmeshactor_201"]=1,
    ["staticmeshactor_202"]=1,
    ["staticmeshactor_203"]=1,
    ["staticmeshactor_206"]=1,
    ["staticmeshactor_207"]=1,
    ["staticmeshactor_208"]=1,
    ["staticmeshactor_209"]=1,
    ["staticmeshactor_211"]=2,
    ["staticmeshactor_218"]=1,
    ["staticmeshactor_219"]=1,
    ["staticmeshactor_221"]=1,
    ["staticmeshactor_222"]=1,
    ["staticmeshactor_223"]=1,
    ["staticmeshactor_226"]=1,
    ["staticmeshactor_228"]=1,
    ["staticmeshactor_231"]=2,
    ["staticmeshactor_232"]=1,
    ["staticmeshactor_233"]=2,
    ["staticmeshactor_236"]=1,
    ["staticmeshactor_238"]=1,
    ["staticmeshactor_24"]=2,
    ["staticmeshactor_240"]=1,
    ["staticmeshactor_246"]=1,
    ["staticmeshactor_247"]=1,
    ["staticmeshactor_249"]=2,
    ["staticmeshactor_25"]=2,
    ["staticmeshactor_250"]=1,
    ["staticmeshactor_252"]=2,
    ["staticmeshactor_255"]=1,
    ["staticmeshactor_263"]=2,
    ["staticmeshactor_265"]=1,
    ["staticmeshactor_266"]=1,
    ["staticmeshactor_268"]=2,
    ["staticmeshactor_269"]=2,
    ["staticmeshactor_274"]=2,
    ["staticmeshactor_277"]=2,
    ["staticmeshactor_280"]=2,
    ["staticmeshactor_283"]=2,
    ["staticmeshactor_285"]=1,
    ["staticmeshactor_286"]=1,
    ["staticmeshactor_29"]=1,
    ["staticmeshactor_295"]=1,
    ["staticmeshactor_296"]=1,
    ["staticmeshactor_30"]=1,
    ["staticmeshactor_300"]=1,
    ["staticmeshactor_301"]=1,
    ["staticmeshactor_302"]=1,
    ["staticmeshactor_304"]=1,
    ["staticmeshactor_309"]=1,
    ["staticmeshactor_31"]=1,
    ["staticmeshactor_311"]=1,
    ["staticmeshactor_312"]=1,
    ["staticmeshactor_313"]=1,
    ["staticmeshactor_315"]=1,
    ["staticmeshactor_316"]=1,
    ["staticmeshactor_319"]=2,
    ["staticmeshactor_32"]=1,
    ["staticmeshactor_321"]=2,
    ["staticmeshactor_322"]=2,
    ["staticmeshactor_323"]=2,
    ["staticmeshactor_326"]=2,
    ["staticmeshactor_33"]=1,
    ["staticmeshactor_336"]=2,
    ["staticmeshactor_339"]=2,
    ["staticmeshactor_34"]=1,
    ["staticmeshactor_347"]=2,
    ["staticmeshactor_35"]=1,
    ["staticmeshactor_351"]=2,
    ["staticmeshactor_355"]=2,
    ["staticmeshactor_356"]=2,
    ["staticmeshactor_357"]=2,
    ["staticmeshactor_359"]=2,
    ["staticmeshactor_36"]=1,
    ["staticmeshactor_360"]=2,
    ["staticmeshactor_361"]=2,
    ["staticmeshactor_363"]=2,
    ["staticmeshactor_365"]=1,
    ["staticmeshactor_366"]=1,
    ["staticmeshactor_367"]=1,
    ["staticmeshactor_37"]=1,
    ["staticmeshactor_372"]=1,
    ["staticmeshactor_373"]=1,
    ["staticmeshactor_374"]=1,
    ["staticmeshactor_379"]=1,
    ["staticmeshactor_381"]=1,
    ["staticmeshactor_39"]=1,
    ["staticmeshactor_391"]=1,
    ["staticmeshactor_392"]=1,
    ["staticmeshactor_395"]=1,
    ["staticmeshactor_397"]=2,
    ["staticmeshactor_398"]=2,
    ["staticmeshactor_401"]=2,
    ["staticmeshactor_402"]=2,
    ["staticmeshactor_403"]=2,
    ["staticmeshactor_404"]=2,
    ["staticmeshactor_405"]=2,
    ["staticmeshactor_406"]=1,
    ["staticmeshactor_409"]=1,
    ["staticmeshactor_410"]=1,
    ["staticmeshactor_411"]=1,
    ["staticmeshactor_412"]=1,
    ["staticmeshactor_413"]=1,
    ["staticmeshactor_414"]=1,
    ["staticmeshactor_415"]=1,
    ["staticmeshactor_416"]=1,
    ["staticmeshactor_417"]=1,
    ["staticmeshactor_418"]=1,
    ["staticmeshactor_419"]=1,
    ["staticmeshactor_42"]=1,
    ["staticmeshactor_420"]=1,
    ["staticmeshactor_421"]=1,
    ["staticmeshactor_422"]=1,
    ["staticmeshactor_423"]=2,
    ["staticmeshactor_424"]=2,
    ["staticmeshactor_426"]=2,
    ["staticmeshactor_428"]=1,
    ["staticmeshactor_429"]=1,
    ["staticmeshactor_430"]=1,
    ["staticmeshactor_431"]=1,
    ["staticmeshactor_432"]=1,
    ["staticmeshactor_433"]=1,
    ["staticmeshactor_434"]=1,
    ["staticmeshactor_435"]=1,
    ["staticmeshactor_436"]=1,
    ["staticmeshactor_437"]=1,
    ["staticmeshactor_438"]=1,
    ["staticmeshactor_439"]=1,
    ["staticmeshactor_44"]=1,
    ["staticmeshactor_440"]=1,
    ["staticmeshactor_441"]=1,
    ["staticmeshactor_442"]=1,
    ["staticmeshactor_443"]=1,
    ["staticmeshactor_444"]=1,
    ["staticmeshactor_445"]=1,
    ["staticmeshactor_446"]=1,
    ["staticmeshactor_447"]=1,
    ["staticmeshactor_448"]=1,
    ["staticmeshactor_449"]=1,
    ["staticmeshactor_450"]=1,
    ["staticmeshactor_451"]=1,
    ["staticmeshactor_452"]=1,
    ["staticmeshactor_453"]=1,
    ["staticmeshactor_454"]=1,
    ["staticmeshactor_456"]=1,
    ["staticmeshactor_457"]=1,
    ["staticmeshactor_458"]=1,
    ["staticmeshactor_459"]=1,
    ["staticmeshactor_46"]=2,
    ["staticmeshactor_460"]=1,
    ["staticmeshactor_461"]=1,
    ["staticmeshactor_462"]=1,
    ["staticmeshactor_463"]=1,
    ["staticmeshactor_466"]=1,
    ["staticmeshactor_467"]=1,
    ["staticmeshactor_468"]=1,
    ["staticmeshactor_469"]=1,
    ["staticmeshactor_470"]=1,
    ["staticmeshactor_474"]=2,
    ["staticmeshactor_476"]=1,
    ["staticmeshactor_478"]=2,
    ["staticmeshactor_479"]=2,
    ["staticmeshactor_482"]=2,
    ["staticmeshactor_483"]=2,
    ["staticmeshactor_484"]=2,
    ["staticmeshactor_485"]=2,
    ["staticmeshactor_486"]=2,
    ["staticmeshactor_488"]=2,
    ["staticmeshactor_49"]=2,
    ["staticmeshactor_490"]=2,
    ["staticmeshactor_492"]=2,
    ["staticmeshactor_494"]=2,
    ["staticmeshactor_496"]=2,
    ["staticmeshactor_497"]=2,
    ["staticmeshactor_498"]=2,
    ["staticmeshactor_499"]=2,
    ["staticmeshactor_50"]=2,
    ["staticmeshactor_501"]=2,
    ["staticmeshactor_503"]=1,
    ["staticmeshactor_504"]=1,
    ["staticmeshactor_505"]=2,
    ["staticmeshactor_506"]=2,
    ["staticmeshactor_518"]=1,
    ["staticmeshactor_519"]=1,
    ["staticmeshactor_520"]=2,
    ["staticmeshactor_521"]=2,
    ["staticmeshactor_522"]=2,
    ["staticmeshactor_523"]=2,
    ["staticmeshactor_524"]=2,
    ["staticmeshactor_525"]=2,
    ["staticmeshactor_528"]=2,
    ["staticmeshactor_530"]=2,
    ["staticmeshactor_534"]=2,
    ["staticmeshactor_549"]=1,
    ["staticmeshactor_55"]=1,
    ["staticmeshactor_550"]=1,
    ["staticmeshactor_552"]=2,
    ["staticmeshactor_57"]=1,
    ["staticmeshactor_6"]=1,
    ["staticmeshactor_61"]=1,
    ["staticmeshactor_63"]=1,
    ["staticmeshactor_65"]=2,
    ["staticmeshactor_66"]=1,
    ["staticmeshactor_67"]=1,
    ["staticmeshactor_71"]=2,
    ["staticmeshactor_73"]=1,
    ["staticmeshactor_75"]=1,
    ["staticmeshactor_78"]=1,
    ["staticmeshactor_8"]=1,
    ["staticmeshactor_83"]=1,
    ["staticmeshactor_85"]=1,
    ["staticmeshactor_86"]=1,
    ["staticmeshactor_89"]=1,
    ["staticmeshactor_95"]=2,
    ["staticmeshactor_97"]=1,
}
local prison={
    ["sm_jail_cell_bars_doorway2_10"]=1,
    ["sm_jail_cell_bars_doorway2_14"]=1,
    ["sm_jail_cell_bars_doorway2_18"]=1,
    ["sm_jail_cell_bars_doorway2_22"]=1,
    ["sm_jail_cell_bars_doorway2_26"]=1,
    ["sm_jail_cell_bars_doorway2_30"]=1,
    ["sm_jail_cell_bars_doorway2_34"]=1,
    ["sm_jail_cell_bars_doorway2_6"]=1,
    ["sm_jail_cell_bars_doorway2_84"]=1,
    ["sm_jail_cell_bars_doorway3_11"]=1,
    ["sm_jail_cell_bars_doorway3_15"]=1,
    ["sm_jail_cell_bars_doorway3_19"]=1,
    ["sm_jail_cell_bars_doorway3_23"]=1,
    ["sm_jail_cell_bars_doorway3_27"]=1,
    ["sm_jail_cell_bars_doorway3_31"]=1,
    ["sm_jail_cell_bars_doorway3_35"]=1,
    ["sm_jail_cell_bars_doorway3_7"]=1,
    ["sm_jail_cell_bars_doorway5_12"]=1,
    ["sm_jail_cell_bars_doorway5_16"]=1,
    ["sm_jail_cell_bars_doorway5_20"]=1,
    ["sm_jail_cell_bars_doorway5_24"]=1,
    ["sm_jail_cell_bars_doorway5_28"]=1,
    ["sm_jail_cell_bars_doorway5_32"]=1,
    ["sm_jail_cell_bars_doorway5_33"]=1,
    ["sm_jail_cell_bars_doorway5_37"]=1,
    ["sm_jail_cell_bars_doorway5_8"]=1,
    ["sm_jail_cell_bars_doorway_13"]=1,
    ["sm_jail_cell_bars_doorway_17"]=1,
    ["sm_jail_cell_bars_doorway_21"]=1,
    ["sm_jail_cell_bars_doorway_25"]=1,
    ["sm_jail_cell_bars_doorway_29"]=1,
    ["sm_jail_cell_bars_doorway_5"]=1,
    ["sm_jail_cell_bars_doorway_9"]=1,
    ["sm_station_metal_bench3_34"]=2,
    ["sm_station_metal_bench3_55"]=2,
    ["sm_station_metal_bench4_75"]=2,
    ["sm_station_metal_bench5_64"]=2,
    ["sm_station_metal_bench5_65"]=2,
    ["sm_station_metal_bench5_67"]=2,
    ["sm_station_metal_bench5_69"]=2,
    ["sm_station_metal_bench5_71"]=2,
    ["sm_station_metal_bench5_73"]=2,
    ["sm_station_metal_bench5_76"]=2,
}
local function permeable(a,hit,finish)
    if a:IsA("/Script/Engine.Pawn") then return false end
    local key=name(a):lower()
    local path=a.GetFullName and a:GetFullName():lower() or ""
    local rule
    if a:IsA("/Script/Engine.StaticMeshActor") then
        local c=a.StaticMeshComponent
        if valid(c) then
            local asset=c.StaticMesh
            if valid(asset) then
                rule=materials[name(asset):lower()]
                if not rule then return false end
            end
        end
    end
    if not rule then
        if path:find("dlc05_art.",1,true) then rule=art[key]
        elseif path:find("dlc05_prison_art.",1,true) then rule=prison[key] end
    end
    if rule==1 then return true end
    local point=hit.ImpactPoint
    if rule==2 and point then
        return (point.X-finish.X)^2+(point.Y-finish.Y)^2+(point.Z-finish.Z)^2<=325^2
    end
    return false
end

-- Only individual decoration actors. Leave native destructibles and mission objects alone.
local propTypes={
    sm_coffeemug_01a=1,sm_coffeemug_01b=1,sm_coffeemug_01c=1,sm_mug_002=1,
    sm_flower_vase_b=1,sm_flower_vase_c=1,sm_coffeepot_01a=2,
    sm_pfs_monitor_a=3,sm_pfs_monitor_b=3,sm_computermonitor_01a=3,
    sm_g915_keyboard=4,sm_keyboard_002=4,sm_ergonomic_keyboard=4,
    sm_telephone_01a=4,sm_telephone=4,sm_prop_station_telephone=4,sm_office_phone=4,
    sm_headphones=4
}
local effects={
    {"/Game/Blueprints/Environment/Destructible/FX/P_Ceramic_Smash","Drink_Glasses_Break",0.76},
    {"/Game/Blueprints/Environment/Destructible/FX/P_Drink_Smash","Bottle_Break",0.85},
    {"/Game/Blueprints/Environment/Destructible/FX/P_GlassSmash_TV","TV_Break",0.72},
    {"/Game/ReadyOrNot/Assets/Particles/Weapon_VFX/Particles/P_VFX_Impact_Plastic","Plastic_Bottles_Break",1.2}
}
local function propKind(s,a)
    if not belongs(a,s.w) or name(a:GetClass())~="StaticMeshActor" or a.bHidden
        or not a:HasAuthority() or a:IsActorBeingDestroyed() or not a:GetActorEnableCollision() then return end
    local c=a:K2_GetRootComponent()
    if not valid(c) or name(c:GetClass())~="StaticMeshComponent" or not same(c:GetOwner(),a)
        or not valid(c.StaticMesh) then return end
    return propTypes[name(c.StaticMesh):lower()]
end
local function propEffects(s,k,pos,dir)
    local e=effects[k]
    events[e[2]]="Surfaces/Impacts/Destructable/"
    attempt("break sound",function() sound(s,e[2],pos) end)
    local fx=load(e[1].."."..e[1]:match("([^/]+)$"))
    if not valid(fx) or not fx:IsA("/Script/Engine.ParticleSystem") then return end
    local scale={X=e[3],Y=e[3],Z=e[3]}
    local rot={Pitch=0,Yaw=math.deg(math.atan(-dir.Y,-dir.X)),Roll=0}
    if not attempt("team debris",function() return teamParticle(s,fx,pos,rot,scale) end) then
        U.GetGameplayStatics():SpawnEmitterAtLocation(s.w,fx,pos,rot,scale,true,0,true)
    end
end
local function breakProp(s,a,k,pos,dir)
    if not k or propKind(s,a)~=k then return end
    s.broken=s.broken or {}
    local id=a:GetAddress()
    if s.broken[id] then return end
    local rec={actor=a,old=snapshot(a)}
    s.broken[id]=rec
    if connected(s) then attempt("prop replication",function() wake(a) end) end
    local ok,err=pcall(function()
        a:SetActorHiddenInGame(true)
        a:SetActorEnableCollision(false)
    end)
    if not ok then
        attempt("prop rollback",function() a:SetActorHiddenInGame(rec.old.hidden);a:SetActorEnableCollision(rec.old.collision) end)
        log("prop change failed "..tostring(err));return
    end
    rec.done=true
    if a.bReplicates then attempt("publish prop",function() a:ForceNetUpdate() end) end
    log("broken "..name(a).." kind="..k)
    attempt("prop effects",function() propEffects(s,k,pos,dir) end)
end
local function restoreProps(s)
    for id,r in pairs(s.broken or {}) do
        attempt("restore prop",function()
            local a,old=r.actor,r.old
            if not belongs(a,s.w) or not a:HasAuthority() then return end
            a:SetActorEnableCollision(old.collision)
            a:SetActorHiddenInGame(old.hidden)
            if a.bReplicates then
                a:ForceNetUpdate()
                ExecuteInGameThreadWithDelay(750,function()
                    if not s.epoch.live or not belongs(a,s.w) then return end
                    local again=S and S.broken and S.broken[id]
                    if again then again.old=old;return end
                    attempt("prop net reset",function()
                        a.bAlwaysRelevant=old.relevant
                        if type(old.dormancy)=="number" then a:SetNetDormancy(old.dormancy) end
                        if not old.replicates then a:SetReplicates(false) end
                    end)
                end)
            end
        end)
    end
    s.broken={}
end
local function aim(s,origin,dir,shooter,weapon)
    local best,dist,head=nil,16000,false
    for _,t in ipairs(s.targets) do
        if not s.records[t.id] and valid(t.body) and npc(t.actor,s.w) and not t.actor.bHidden then
            for _,pt in ipairs(t.points) do
                local v=(valid(pt[4]) and pt[4] or t.body):GetSocketLocation(pt[1])
                local x,y,z=v.X-origin.X,v.Y-origin.Y,v.Z-origin.Z
                local d=x*dir.X+y*dir.Y+z*dir.Z
                local r2=x*x+y*y+z*z-d*d
                if d>0 and d<dist and r2<=pt[2]*pt[2] then
                    best,dist,head=t,d,pt[3]
                end
            end
        end
    end
    local finish={X=origin.X+dist*dir.X,Y=origin.Y+dist*dir.Y,Z=origin.Z+dist*dir.Z}
    local hit={}
    if U.GetKismetSystemLibrary():LineTraceSingle(s.p,origin,finish,0,false,{shooter,weapon},0,hit,true,blank,blank,0) then
        local a=U.GetActorFromHitResult(hit)
        -- Only the first blocker, never a retrace through another surface.
        local k=attempt("inspect prop",function() return propKind(s,a) end)
        if k then
            local v=hit.ImpactPoint
            return nil,false,{X=v.X,Y=v.Y,Z=v.Z},a,k
        end
        if best and not same(a,best.actor) and name(s.w):lower()=="ron_station_dlc05_core" then
            hit={}
            if not U.GetKismetSystemLibrary():LineTraceSingle(s.p,origin,finish,0,true,{shooter,weapon},0,hit,true,blank,blank,0) then
                return best,head,finish
            end
            a=U.GetActorFromHitResult(hit)
        end
        if best and name(s.w):lower()=="ron_station_dlc05_core" then
            local ignored={shooter,weapon}
            local visited={}
            for i=1,12 do
                if not valid(a) or same(a,best.actor) then break end
                local address=a:GetAddress()
                if visited[address] then break end
                visited[address]=true
                local old=s.records[address]
                local down=old and old.phase=="done" and same(a,old.target.actor)
                local glass=name(a):lower()=="sm_fastfood_cojitas_window_b_632" 
                if not (down or glass or permeable(a,hit,finish)) then break end
                s.passLog=s.passLog or {}
                if not s.passLog[address] then
                    s.passLog[address]=true
                    log("trace continued past "..name(a).." for "..best.label)
                end
                ignored[#ignored+1]=a
                hit={}
                if not U.GetKismetSystemLibrary():LineTraceSingle(s.p,origin,finish,0,true,ignored,0,hit,true,blank,blank,0) then
                    return best,head,finish
                end
                a=U.GetActorFromHitResult(hit)
            end
        end
        if best and best.part and same(a,best.actor) then return best,head,finish end
        for _,t in ipairs(s.targets) do
            if not t.part and same(a,t.actor) and not s.records[t.id] and npc(a,s.w) then
                local bone=attempt("trace bone",function() return hit.BoneName:ToString():lower() end)
                local v=hit.ImpactPoint
                return t,bone=="head" or (best==t and head),v and {X=v.X,Y=v.Y,Z=v.Z} or (best==t and finish)
            end
        end
        s.blockedLog=s.blockedLog or {}
        if best and s.blockedLog[best.id]~=(valid(a) and name(a) or "world") then
            s.blockedLog[best.id]=valid(a) and name(a) or "world"
            log("blocked "..best.label.." by "..(valid(a) and name(a) or "world"))
        end
        return -- wall, other prop or player
    end
    return best,head,finish
end
local function vector(v) return {X=v.X,Y=v.Y,Z=v.Z} end
local function shooterOK(s,p)
    return belongs(p,s.w) and p:IsA(PLAYER) and p:HasAuthority()
        and (same(p,s.p) or (p:IsPlayerControlled() and valid(p.PlayerState)))
end
-- Retain per-round credit across pawn replacement when PlayerState survives.
-- Never identify two people by display name or recycled pawn addresses.
local function contribution(s,p)
    s.stats=s.stats or {}
    local key=same(p,s.p) and "host" or p.PlayerState:GetAddress()
    local row=s.stats[key]
    if not row or (key~="host" and not same(row.state,p.PlayerState)) then
        row={shots=0,hits=0,heads=0,state=p.PlayerState}
        if s.result then return row end
        s.stats[key]=row
    end
    return row
end
local function totals(s)
    local team={shots=0,hits=0,heads=0}
    for _,r in pairs(s.stats or {}) do
        r.hits=0;r.heads=0
        team.shots=team.shots+r.shots
    end
    for _,r in pairs(s.records) do
        if r.phase=="done" and r.credit then
            local c=r.credit
            c.hits=c.hits+1;team.hits=team.hits+1
            if r.head then c.heads=c.heads+1;team.heads=team.heads+1 end
        end
    end
    return team
end
local function accuracy(c)
    return c.shots>0 and ("%d%%"):format(math.floor(100*c.hits/c.shots+0.5)) or "—"
end
local function capture(s,path,obj,arg1,arg2,known,rounds)
    if s.rows or (s.report and s.report.finished) then return end
    if not valid(obj) or not host(s.w,s.pc,s.p) then return end
    local weapon,shooter
    if path=="ReadyOrNotCharacter:OnEquippedWeaponFire" then
        shooter=obj
        weapon=arg1 and arg1:get()
    else
        weapon=obj
        shooter=known
        if not shooter and same(weapon,s.p:GetEquippedWeapon()) then shooter=s.p end
        if not shooter then
            for _,p in ipairs(s.players) do
                if shooterOK(s,p) and same(weapon,p:GetEquippedWeapon()) then shooter=p;break end
            end
        end
    end
    if not shooterOK(s,shooter) or not same(weapon,shooter:GetEquippedWeapon()) then return end
    if not valid(weapon) or not weapon:IsA(RON.."BaseWeapon")
        or name(weapon:GetClass())=="Primary_M4A1_D_Temp_C" then return end
    if attempt("lethality",function() return weapon:IsLessLethalWeapon() end)~=false then return end
    local now=time(s.w)
    local id=shooter:GetAddress()
    local prev=s.shots[id]
    local addr=weapon:GetAddress()
    local equipped=path=="ReadyOrNotCharacter:OnEquippedWeaponFire"
    local delta=prev and now-prev.at or math.huge
    local duplicate=prev and prev.weapon==addr and delta>=0 and
        (delta<0.035 or (prev.sample and delta<0.055 and not rounds))
    -- A provisional eye ray may miss. Accept one precise follow-up without
    -- charging another round or applying a second hit.
    if duplicate and not rounds and (prev.resolved or not prev.provisional or equipped) then return end
    local c=contribution(s,shooter)
    if not duplicate or rounds then
        c.shots=c.shots+(rounds or 1)
        prev={at=now,weapon=addr,sample=rounds~=nil,first=not prev}
        s.shots[id]=prev
        local mag=s.ammo[id]
        if not rounds and mag and mag.addr==addr then
            mag.events=(mag.events or 0)+1;mag.eventAt=now
        end
    end
    prev.provisional=equipped
    local localShot=same(shooter,s.p)
    local o,d
    if localShot then
        local cam=s.pc.PlayerCameraManager
        o=vector(cam:GetCameraLocation())
        d=vector(U.GetKismetMathLibrary():GetForwardVector(cam:GetCameraRotation()))
    else
        local eye,rot={},{}
        shooter:GetActorEyesViewPoint(eye,rot)
        o=vector(eye)
        d=vector(U.GetKismetMathLibrary():GetForwardVector(shooter:GetBaseAimRotation()))
    end
    if path=="BaseMagazineWeapon:Multicast_OnFire" or path=="BaseMagazineWeapon:Multicast_PerformHitscan" then
        attempt("shot vectors",function()
            local v,l
            if path=="BaseMagazineWeapon:Multicast_OnFire" then
                v=vector(arg1:get());l=vector(arg2:get())
            else
                local data=arg1:get()
                v=vector(data.Direction);l=vector(data.Location)
            end
            local norm=math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)
            if norm>0.01 and norm<2 and (l.X-o.X)^2+(l.Y-o.Y)^2+(l.Z-o.Z)^2<22500 then
                o=l; d={X=v.X/norm,Y=v.Y/norm,Z=v.Z/norm}
            end
        end)
    end
    if prev.first then prev.first=false;log((localShot and "host" or "peer").." fire "..path) end
    local t,head,pos,prop,kind=aim(s,o,d,shooter,weapon)
    prev.resolved=t~=nil or prop~=nil
    if prop then
        local round=s.shots
        ExecuteInGameThread(function()
            if S==s and round==s.shots and not s.rows and host(s.w,s.pc,s.p) and shooterOK(s,shooter) then
                attempt("break prop",function() breakProp(s,prop,kind,pos,d) end)
            end
        end)
        return
    end
    local round=s.shots
    if not t then return end
    -- Leave the firing event before creating any actors or invoking other RPCs.
    ExecuteInGameThread(function()
        if S==s and round==s.shots and not s.rows and host(s.w,s.pc,s.p) and shooterOK(s,shooter) then attempt("begin",function() begin(s,t,head,pos,d,c) end) end
    end)
end
local function hook(path)
    if hooks[path] then return true end
    return attempt("hook "..path,function()
        local id=RegisterHook(RON..path,function(ctx,arg1,arg2)
            local s=S
            if s then attempt("fire "..path,function() capture(s,path,ctx:get(),arg1,arg2) end) end
        end)
        if id then hooks[path]=true;log("listening "..path);return true end
    end)
end
-- Some native firing paths never go through the reflected callbacks.
-- Only accept a decrease in the same magazine of the same equipped gun.
local function sample(s,now,p)
    if not shooterOK(s,p) then return end
    local id=p:GetAddress()
    local a=p:GetEquippedWeapon()
    if not valid(a) or not a:IsA(RON.."BaseMagazineWeapon")
        or name(a:GetClass())=="Primary_M4A1_D_Temp_C" or p:IsReloading()
        or (same(p,s.p) and s.pc.bShowMouseCursor) or a:IsPlayingDraw() or a:IsPlayingHolster() then
        s.ammo[id]=nil;return
    end
    local n=a:GetAmmo()
    local prev=s.ammo[id]
    local addr,index=a:GetAddress(),a.MagIndex
    if not prev or prev.addr~=addr or prev.index~=index or n<0 or n>prev.n then
        s.ammo[id]={addr=addr,index=index,n=n}
        return
    end
    local spent=prev.n-n
    prev.n=n
    if prev.eventAt and now-prev.eventAt>0.16 then prev.events=0 end
    if spent<=0 then return end
    local matched=math.min(spent,prev.events or 0)
    prev.events=(prev.events or 0)-matched
    if spent<=4 and spent>matched then
        -- Account for a burst, but never invent multiple hits from one view.
        capture(s,"magazine",a,nil,nil,p,spent-matched)
    end
end
local function restorePeer(s,item)
    local p=item.pawn
    if not belongs(p,s.w) or not p:HasAuthority() or not same(p.PlayerState,item.state) then return end
    if item.unarmed then p:SetUnarmedState(true) end
    if item.low then p:SetForceLowReady(true) end
    if item.unarmed or item.low then p:ForceNetUpdate() end
end
local function unlockPeers(s)
    for _,item in pairs(s.joined or {}) do
        local p=item.pawn
        if shooterOK(s,p) and same(p.PlayerState,item.state) and not same(s.p,p) then
            attempt("peer weapon state",function()
                local changed=false
                if p.bIsUnarmed==true then
                    if item.initialUnarmed then item.unarmed=true end
                    p:SetUnarmedState(false);changed=true
                end
                if p.bForceLowReady==true then
                    if item.initialLow then item.low=true end
                    p:SetForceLowReady(false);changed=true
                end
                if changed then p:ForceNetUpdate() end
            end)
        end
    end
end
local function players(s)
    local list={s.p}
    for _,p in ipairs(getActors(s.w,PLAYER)) do
        if not same(p,s.p) and shooterOK(s,p) then list[#list+1]=p end
    end
    local live={}
    for _,p in ipairs(list) do live[p:GetAddress()]=true end
    for id in pairs(s.ammo) do if not live[id] then s.ammo[id]=nil end end
    for id in pairs(s.shots) do if not live[id] then s.shots[id]=nil end end
    s.joined=s.joined or {}
    for id,item in pairs(s.joined) do
        if not live[id] then
            attempt("release peer",function() restorePeer(s,item) end)
            s.joined[id]=nil
        end
    end
    for _,p in ipairs(list) do
        local id=p:GetAddress()
        local item=s.joined[id]
        if not same(p,s.p) and p.bReplicates and (not item or not same(item.state,p.PlayerState)) then
            if item then s.ammo[id]=nil;s.shots[id]=nil end
            s.joined[id]={pending=true,pawn=p,state=p.PlayerState,
                initialUnarmed=p.bIsUnarmed,initialLow=p.bForceLowReady}
        end
    end
    if #list~=#s.players then log("players="..#list) end
    s.players=list
end
local suspended=false
local function releaseZones(s)
    for _,z in ipairs(getActors(s.w,RON.."ForceLowReadyVolume")) do
        if z:HasAuthority() then
            local id=z:GetAddress()
            if not s.low[id] or not valid(s.low[id].zone) then
                s.low[id]={zone=z,aim=z.bForceLowReadyWhileAimingAt,inside=z.bForceLowReadyWhileInside}
                log("low-ready zone "..name(z).." aim="..tostring(z.bForceLowReadyWhileAimingAt).." inside="..tostring(z.bForceLowReadyWhileInside))
            end
            if z.bForceLowReadyWhileAimingAt then z.bForceLowReadyWhileAimingAt=false end
            if z.bForceLowReadyWhileInside then z.bForceLowReadyWhileInside=false end
        end
    end
end
local function ranges(s)
    for _,zone in ipairs(getActors(s.w,RON.."LobbyFiringRangeArea")) do
        local box=zone.RootComponent
        if valid(box) and box:IsA("/Script/Engine.BoxComponent") then
            local key=box:GetAddress()
            if not s.zones[key] or not valid(s.zones[key].box) then
                local old=vector(box:GetUnscaledBoxExtent())
                s.zones[key]={box=box,old=old}
                box:SetBoxExtent({X=math.max(18000,old.X),Y=math.max(18000,old.Y),Z=math.max(8000,old.Z)},true)
                log("range extended "..name(zone))
            end
        end
    end
end
local function unlock(s)
    local p=s.p
    if valid(s.gs) and s.gs.bDisableEquipment==true then s.gs.bDisableEquipment=false end
    if p.bIsUnarmed==true then p:SetUnarmedState(false) end
    if p.bForceLowReady==true then p:SetForceLowReady(false) end
end
-- Use just the vanilla score rows. The mission controller would start travel.
local remote
local function clearReport(s)
    local a=s.roll
    s.roll=nil
    if a and a.input and valid(s.pc) then
        attempt("cursor",function() s.pc.bShowMouseCursor=a.cursor end)
        attempt("look",function() if a.look then s.pc:SetIgnoreLookInput(false) end end)
        attempt("move",function() if a.move then s.pc:SetIgnoreMoveInput(false) end end)
        attempt("game input",function() a.lib:SetInputMode_GameOnly(s.pc,true) end)
    end
    for _,u in ipairs(s.rows or {}) do
        if valid(u) then attempt("remove row",function() u:RemoveFromParent() end) end
    end
    s.rows=nil;s.closeAt=nil
end
local function reveal(w)
    for _=1,12 do
        if not valid(w) then return end
        w:SetVisibility(3)
        w:SetRenderOpacity(1)
        w:SetRenderTranslation({X=0,Y=0})
        w:SetRenderScale({X=1,Y=1})
        local parent=w:GetParent()
        if valid(parent) and parent:IsA("/Script/UMG.WidgetSwitcher") then parent:SetActiveWidget(w) end
        w=parent
    end
end
-- Keep the native mission end hierarchy, animation, navigation and rating intact.
local function stationDetails(s,a)
    local found={}
    local path="/Game/Blueprints/Widgets/MissionScore/W_MissionScore"
    a.lib:GetAllWidgetsOfClass(s.w,found,load(path..".W_MissionScore_C"),false)
    for _,item in ipairs(found) do
        local score=unwrap(item)
        if valid(score) and score:IsVisible() and same(score:GetOwningPlayer(),s.pc) then
            local rows=a.rows
            local n=#rows
            local panel=score.W_Briefing_Objectives_List
            local meter=score.Scores.RatingProgressMeter
            if not valid(meter) or not valid(meter.txt_Grade) then
                local list={}
                local root="/Game/Blueprints/Widgets/MissionScore/W_MissionScore_Progress"
                a.lib:GetAllWidgetsOfClass(s.w,list,load(root..".W_MissionScore_Progress_C"),false)
                for _,v in ipairs(list) do
                    local candidate=unwrap(v)
                    if valid(candidate) and same(candidate:GetOwningPlayer(),s.pc) and valid(candidate.txt_Grade) then meter=candidate;break end
                end
            end
            if valid(meter) and valid(meter.txt_Grade) then
                a.meter=meter
                log("native rating "..name(meter).." "..rows.rating.grade.." "..rows.rating.points)
            else log("native rating missing") end
            a.scorePanel=score.Scores
            score.txt_CurrentTime:SetText(FText(rows[n][2]..".00"))
            score.txt_DifficultyName:SetText(FText("警局陷落"))
            log("native details "..name(score).." panel="..tostring(valid(panel)))
            if not valid(panel) then return end
            local box=panel.VB_ScoreList
            if not valid(box) then box=panel.VB_Scores end
            if not valid(box) then box=panel.VB_ObjectiveList end
            if not valid(box) then box=panel.VB_Objectives end
            if not valid(box) then log("no objective list");return end
            local root="/Game/Blueprints/Widgets/MissionScore/W_MissionScore_ScorePanel_Entry"
            local cls=load(root..".W_MissionScore_ScorePanel_Entry_C")
            if not valid(cls) then return end
            local lines={}
            local count=0
            for i=2,n-3 do
                lines[#lines+1]=rows[i]
                local x,y=rows[i][2]:match("(%d+)/(%d+)")
                if x==y then count=count+1 end
            end
            a.completion=count.."/"..#lines
            if valid(panel.txt_Count) then panel.txt_Count:SetText(FText(count.."/"..#lines)) end
            lines[#lines+1]={"外围警员",tostring(rows.outside)}
            lines[#lines+1]={"主楼完成","+6000"}
            lines[#lines+1]={"可选目标  "..rows.rating.done.."/"..rows.rating.total,"+"..rows.rating.bonus}
            lines[#lines+1]=rows[n-2]
            lines[#lines+1]=rows[n-1]
            if s.result and s.stats and s.stats.host then
                local me=s.stats.host
                lines[#lines+1]={"个人命中 / 射击",me.hits.."/"..me.shots}
                lines[#lines+1]={"个人头部 / 命中率",me.heads.." / "..accuracy(me)}
                lines[#lines+1]={"全队命中 / 射击",s.result.hits.."/"..s.result.shots}
            end
            lines[#lines+1]={"行动总分",tostring(rows.rating.points)}
            reveal(panel);reveal(box)
            a.details={}
            for _,line in ipairs(lines) do
                local u=a.lib:Create(s.w,cls,s.pc)
                box:AddChildToVerticalBox(u)
                u:SetVisibility(3)
                u.txt_ScoreName:SetText(FText(line[1]))
                u.txt_ScoreValue:SetText(FText(line[2]))
                u.txt_ScoreCount:SetText(FText(""))
                reveal(u.txt_ScoreName);reveal(u.txt_ScoreValue);reveal(u.img_ScoreBG)
                u:SetRenderOpacity(0)
                table.insert(a.details,u)
            end
            log("native objective rows "..#a.details)
            return
        end
    end
    log("native score missing "..#found)
end
local function footerHook()
    if hooks.footer then return end
    local path="/Game/Blueprints/Widgets/Menus/W_MissionEnd.W_MissionEnd_C:BndEvt__W_MissionEnd_PageWrapper_K2Node_ComponentBoundEvent_7_OnFooterButtonClicked__DelegateSignature"
    local f=StaticFindObject(path)
    if not valid(f) then log("footer unavailable");return end
    local id=RegisterHook(path,function(ctx,arg)
        attempt("footer event",function()
            local a=S and S.roll
            if not a or not same(ctx:get(),a.menu) then return end
            local key=arg:get()
            key=type(key)=="string" and key or key:ToString()
            log("footer action "..key)
            if key:lower():find("station",1,true) then a.returnAt=time(S.w)+0.6 end
        end)
    end)
    hooks.footer=id
    log("native footer listener "..tostring(id))
end
local function showReport(s,rows)
    clearReport(s)
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local c=load("/Game/Blueprints/Widgets/Menus/W_MissionEnd.W_MissionEnd_C")
    if not valid(c) or not valid(lib) then log("native menu unavailable");return end
    -- A controller RPC can arrive before the score message. Adopt that menu.
    local menu
    if s.guest then
        menu=attempt("find native report",function()
            local found={}
            lib:GetAllWidgetsOfClass(s.w,found,c,true)
            for _,item in ipairs(found) do
                local w=unwrap(item)
                if valid(w) and w:IsInViewport() and same(w:GetOwningPlayer(),s.pc) then return w end
            end
        end)
    end
    local mounted=valid(menu)
    if not mounted then menu=lib:Create(s.w,c,s.pc) end
    if not valid(menu) then log("native create failed");return end
    s.rows={menu}
    attempt('footer listener',footerHook)
    s.roll={rows=rows,menu=menu,lib=lib,input=true,cursor=s.pc.bShowMouseCursor,start=time(s.w)}
    log("native mounting "..name(menu))
    if mounted then log("using controller mission menu");return end
    menu:AddToViewport(168)
    attempt("activate",function() menu:ActivateWidget() end)
    log("native mounted "..name(menu))
end
local function group(t) return t.zone or 1 end
local sections={"主楼   /   必须完成","外围   /   可选","屋顶   /   可选","地下拘留区   /   可选"}
local function notifyPeers(s,msg,only)
    if not s.players or not connected(s) then return end
    local f=StaticFindObject(PLAYER..":Client_SendToast")
    if not valid(f) or (f:GetFunctionFlags() & 0x01000040)~=0x01000040 then return end
    local sent=false
    local props={}
    f:ForEachProperty(function(p) props[#props+1]=name(p):lower() end)
    if table.concat(props,",")~="inmessage,values" then log("toast signature unavailable");return end
    for _,p in ipairs(s.players) do
        if (not only or same(p,only)) and not same(p,s.p) and shooterOK(s,p) and p.bReplicates then
            attempt("score toast",function()
                p:Client_SendToast(msg,{})
                sent=true
                log("client summary requested, remote display unverified")
            end)
        end
    end
    return sent
end
-- WidgetDataTable MatchEnd_COOP -> W_MissionEnd_C. The controller owns
-- the client RPC. Never broadcast a fabricated GameState mission result.
local function nativePeerPage(s,p)
    local pc=p:GetController()
    if not belongs(pc,s.w) or not same(pc.Pawn,p) or not pc.bReplicates then return "waiting" end
    if not pc:IsA(RON.."ReadyOrNotPlayerController")
        or not pc:HasAuthority() or pc:IsLocalPlayerController() then return false end
    local f=StaticFindObject(RON.."ReadyOrNotPlayerController:Client_CreateWidget")
    if not valid(f) or (f:GetFunctionFlags() & 0x010000c0)~=0x010000c0 then return false end
    local args={}
    f:ForEachProperty(function(v) args[#args+1]=name(v):lower() end)
    if table.concat(args,",")~="widgetname,bforceaddtowidgetstack,bisescapekey" then return false end
    pc:Client_CreateWidget("MatchEnd_COOP",true,false)
    log("requested native MatchEnd_COOP on remote controller, delivery unverified")
    return true
end
local function finishPeers(s,q,only)
    if not q.finalMessage or not s.players or not connected(s) or not host(s.w,s.pc,s.p) then return end
    for _,p in ipairs(s.players) do
        if (not only or same(p,only)) and not same(p,s.p) and shooterOK(s,p) and p.bReplicates then
            local id=p:GetAddress()
            s.joined=s.joined or {}
            local state=s.joined[id] or {}
            s.joined[id]=state
            local now=time(s.w)
            local job=state.delivery
            if not job or job.report~=q then
                job={report=q,tries=0,next=now}
                state.delivery=job
            end
            if not job.done and now>=job.next then
                job.tries=job.tries+1
                job.next=now+math.min(4,2^(job.tries-1))
                if not job.page then
                    local status=attempt("remote mission menu",function() return nativePeerPage(s,p) end)
                    -- No vanilla receipt callback. Never resend after successful submission.
                    if status==true then job.page="sent"
                    elseif status==false or job.tries>=4 then
                        job.page="fallback";log("using score message only")
                    end
                end
                if job.page and not job.summary then
                    job.summary=attempt("peer result",function() return notifyPeers(s,q.finalMessage,p) end)
                    if job.summary or job.tries>=5 then
                        job.done=true
                        if s.result then job.personalAt=now+3 end
                    end
                end
            end
            if job.personalAt and now>=job.personalAt then
                job.personalAt=nil
                attempt("contribution message",function()
                    local c=contribution(s,p)
                    notifyPeers(s,("个人命中 %d/%d · 头部 %d · 命中率 %s | 全队命中 %d/%d"):format(
                        c.hits,c.shots,c.heads,accuracy(c),s.result.hits,s.result.shots),p)
                end)
            end
        end
    end
end
local readyText="警局陷落 | 主楼完成，可继续可选目标，房主按 Y 结算"
local function teamHint(s,q)
    if not q.first or not s.players or not connected(s) then return end
    local left=q.totals[1]-q.counts[1]
    if left<=0 or left>3 then q.hintText=nil;return end
    local rooms,seen={},{}
    for _,t in ipairs(s.targets) do
        if group(t)==1 and not s.records[t.id] and valid(t.body) and t.points and t.points[1] then
            local room=locationName(t,t.body:GetSocketLocation(t.points[1][1]))
            if not seen[room] then seen[room]=true;rooms[#rooms+1]=room end
        end
    end
    if #rooms==0 then return end
    table.sort(rooms)
    q.hintText=("警局陷落 | 主楼剩余 %d · %s"):format(left,table.concat(rooms,"、"))
    if not q.sentLeft or left<q.sentLeft then
        q.sentLeft=left
        notifyPeers(s,q.hintText)
    end
end
-- Coalesce simultaneous arrivals. Re-publish persistent state only.
local function enqueueScene(s)
    local q={}
    for _,r in pairs(s.broken or {}) do
        if r.done then q[#q+1]=r end
    end
    for _,r in pairs(s.records or {}) do
        if r.phase=="done" and (r.phys or r.old) then q[#q+1]=r end
    end
    s.batch=q
end
local function pumpScene(s,now)
    if not s.batch and not s.recheck then return end
    if not connected(s) then s.batch=nil;s.recheck=nil;return end
    if not s.batch and now>=s.recheck then
        s.recheck=nil
        enqueueScene(s)
    end
    local q=s.batch
    if not q then return end
    for i=1,5 do
        local r=table.remove(q)
        if not r then break end
        attempt("publish scene",function()
            if r.target then
                local a=r.target.actor
                if s.records[r.target.id]~=r or not npc(a,s.w) then return end
                if r.phys then shareBody(s,r) end
                if a.bReplicates then a:FlushNetDormancy();a:ForceNetUpdate() end
            elseif belongs(r.actor,s.w) and r.actor:HasAuthority() and r.actor.bHidden then
                wake(r.actor)
            end
        end)
    end
    if #q==0 then s.batch=nil end
end
local function syncJoins(s)
    if not connected(s) then return end
    local pending=false
    for _,p in ipairs(s.players) do
        local item=s.joined and s.joined[p:GetAddress()]
        if item and item.pending and shooterOK(s,p) and p.bReplicates then
            item.pending=false
            pending=true
            local q=s.report
            if q and q.finalMessage then finishPeers(s,q,p)
            elseif q and q.ready then notifyPeers(s,readyText,p)
            elseif q and q.hintText then notifyPeers(s,q.hintText,p)
            elseif q and q.first and q.counts then
                notifyPeers(s,("警局陷落 | 主楼 %d/%d  外围 %d/%d  屋顶 %d/%d  地下 %d/%d"):format(
                    q.counts[1],q.totals[1],q.counts[2],q.totals[2],q.counts[3],q.totals[3],q.counts[4],q.totals[4]),p)
            end
        end
    end
    if pending then
        enqueueScene(s)
        s.recheck=time(s.w)+2.5
        pumpScene(s,time(s.w))
    end
end
local function closeVote(s)
    if valid(s.vote) then s.vote:RemoveFromParent() end
    s.vote=nil
end
-- Never start a real coop referendum in a lobby without a mission vote component.
local function ribbon(s,y,width)
    local path="/Game/Blueprints/Widgets/MissionScore/W_MissionScore_ScorePanel_Entry"
    local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    local u=lib:Create(s.w,load(path..".W_MissionScore_ScorePanel_Entry_C"),s.pc)
    if not valid(u) then return end
    u:AddToViewport(131)
    u:SetDesiredSizeInViewport({X=width,Y=42})
    u:SetPositionInViewport({X=22,Y=y},false)
    u.txt_ScoreCount:SetText(FText(""))
    reveal(u.txt_ScoreName);reveal(u.txt_ScoreValue);reveal(u.img_ScoreBG)
    return u
end
local function offerVote(s)
    if not valid(s.vote) then s.vote=ribbon(s,40,730) end
    if not valid(s.vote) then return end
    local q=s.report
    s.vote.txt_ScoreName:SetText(FText("主楼已完成　按 Y 结算或继续可选目标"))
    s.vote.txt_ScoreValue:SetText(FText((q.last-q.counts[1]).."/"..(q.total-q.totals[1])))
end
local function hideHint(s)
    if valid(s.hint) then s.hint:RemoveFromParent() end
    s.hint=nil
end
local function bearing(o,yaw,v)
    local x,y,z=(v.X-o.X)/100,(v.Y-o.Y)/100,(v.Z-o.Z)/100
    local index=math.floor((math.deg(math.atan(y,x))-yaw+22.5)/45)%8+1
    local side=({"前方","右前","右侧","右后","后方","左后","左侧","左前"})[index]
    local h=math.abs(z)<2 and "同高度" or (z>0 and "上方" or "下方")..math.floor(math.abs(z)+0.5).."米"
    local dist=math.sqrt(x*x+y*y+z*z)
    return dist,side.." "..math.floor(dist+0.5).."米  "..h
end
local function hint(s,now)
    local q=s.report
    if not q or not q.first or q.finished or q.last>=q.total or (q.counts and q.counts[1]>=q.totals[1]) or s.rows then hideHint(s);return end
    if now-(s.lastHit or now)<3 then hideHint(s);return end
    local camera=s.pc.PlayerCameraManager
    local o=camera:GetCameraLocation()
    local yaw=camera:GetCameraRotation().Yaw or 0
    local best,desc=math.huge,nil
    for _,t in ipairs(s.targets) do
        if group(t)==1 and not s.records[t.id] and valid(t.body) and valid(t.actor) and not t.actor.bHidden then
            local pos=t.body:GetSocketLocation(t.points[1][1])
            local d,info=bearing(o,yaw,pos)
            if d<best then best,desc=d,locationName(t,pos).."  "..info end
        end
    end
    if not valid(s.hint) then
        local root="/Game/Blueprints/Widgets/MissionScore/W_MissionScore_ScorePanel_Entry"
        local cls=load(root..".W_MissionScore_ScorePanel_Entry_C")
        local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        if not valid(cls) or not valid(lib) then return end
        local u=lib:Create(s.w,cls,s.pc)
        if not valid(u) then return end
        s.hint=u
        u:AddToViewport(130)
        u:SetDesiredSizeInViewport({X=760,Y=41})
        u:SetPositionInViewport({X=22,Y=40},false)
        u:SetVisibility(3);u:SetRenderOpacity(1)
        reveal(u.txt_ScoreName);reveal(u.txt_ScoreValue);reveal(u.img_ScoreBG)
        if valid(u.txt_ScoreCount) then u.txt_ScoreCount:SetText(FText("")) end
    end
    s.hint.txt_ScoreName:SetText(FText(desc or "等待场景人物加载"))
    s.hint.txt_ScoreValue:SetText(FText("余 "..(q.totals and (q.totals[1]-q.counts[1]) or q.total-q.last)))
end

local function isOfficer(t)
    local k=((t.label or "").." "..(t.meshName or "")):lower()
    for _,word in ipairs({"protest","civilian","sk_medic","janitor","graffiti","benjamin_doc"}) do
        if k:find(word,1,true) then return false end
    end
    return k:find("antiriot",1,true) or k:find("officer",1,true) or k:find("police",1,true)
        or k:find("streetcop",1,true) or k:find("swat",1,true) or k:find("guard",1,true)
        or k:find("detective",1,true) or k:find("riot_body",1,true)
end
local function isOutsideOfficer(t) return group(t)==2 and isOfficer(t) end
local function rating(q)
    local done,total=0,0
    for i=2,4 do
        done=done+q.counts[i];total=total+q.totals[i]
    end
    local complete=q.totals[1]>0 and q.counts[1]==q.totals[1]
    local bonus=total>0 and (4000*done)//total or 0
    local points=(complete and 6000 or 0)+bonus
    local grade=not complete and "F" or points==10000 and "S" or points>=9000 and "A+" or points>=8000 and "A" or points>=7000 and "B" or "C"
    return {grade=grade,points=points,bonus=bonus,done=done,total=total}
end
local function summary(q,heads,outside,elapsed)
    local rows={{"任务结算   /   警局陷落","完成"},outside=outside,rating=rating(q)}
    local n,total=0,0
    for i,section in ipairs(sections) do
        n=n+q.counts[i];total=total+q.totals[i]
        if q.totals[i]>0 then rows[#rows+1]={section,q.counts[i].."/"..q.totals[i]} end
    end
    rows[#rows+1]={"倒地人数   /   已发现",n.."/"..total}
    rows[#rows+1]={"头部命中",tostring(heads)}
    rows[#rows+1]={"行动时间",elapsed}
    local message=("警局陷落 %s %d | 主楼 %d/%d 外围 %d/%d 屋顶 %d/%d 地下 %d/%d | 外警 %d 头部 %d %s"):format(rows.rating.grade,rows.rating.points,q.counts[1],q.totals[1],q.counts[2],q.totals[2],q.counts[3],q.totals[3],q.counts[4],q.totals[4],outside,heads,elapsed)
    return rows,message
end
local function parseSummary(msg)
    if #msg>240 then return end
    local grade,score,a,b,c,d,e,f,g,h,j,k,t=msg:match("^警局陷落 ([SABCF]%+?) (%d+) | 主楼 (%d+)/(%d+) 外围 (%d+)/(%d+) 屋顶 (%d+)/(%d+) 地下 (%d+)/(%d+) | 外警 (%d+) 头部 (%d+) (%d+:%d%d)$")
    if not t or #t>9 then return end
    local q={counts={tonumber(a),tonumber(c),tonumber(e),tonumber(g)},totals={tonumber(b),tonumber(d),tonumber(f),tonumber(h)}}
    local n=0
    for i=1,4 do
        if q.counts[i]>q.totals[i] or q.totals[i]>1000 then return end
        n=n+q.counts[i]
    end
    local r=rating(q)
    if tonumber(j)>q.counts[2] or tonumber(k)>n or tonumber(score)~=r.points or grade~=r.grade or grade=="F" then return end
    return summary(q,tonumber(k),tonumber(j),t)
end
local function evaluate(s,now)
    local q=s.report
    if not q then q={known={},total=0};s.report=q end
    local already=q.finished
    local function add(t)
        if not q.known[t.id] then
            q.known[t.id]=group(t)
            q.total=q.total+1
            if group(t)==1 or not q.ready then q.empty=nil end
        end
    end
    for _,t in ipairs(s.targets) do add(t) end
    local n,heads,outside=0,0,0
    local counts={0,0,0,0}
    for _,r in pairs(s.records) do
        add(r.target)
        if r.phase=="done" then
            n=n+1
            if isOutsideOfficer(r.target) then outside=outside+1 end
            if r.head then heads=heads+1 end
            local i=q.known[r.target.id];counts[i]=counts[i]+1
        end
    end
    if n>0 and not q.first then q.first=s.firstHit or now end
    if n~=q.last and n>0 and q.total-n<=5 then
        for _,t in ipairs(s.targets) do if not s.records[t.id] then log("remaining "..t.label) end end
    end
    if n~=q.last then log(("incident %d/%d"):format(n,q.total));q.last=n end
    q.totals={0,0,0,0};q.counts=counts
    for _,i in pairs(q.known) do q.totals[i]=q.totals[i]+1 end
    if already then return end
    attempt("team location",function() teamHint(s,q) end)
    if counts[1]==0 or counts[1]~=q.totals[1] then
        q.empty=nil;q.ready=nil;q.accept=nil;closeVote(s);return
    end
    if not q.empty then q.empty=now;return end
    if now-q.empty<3.8 then return end
    if n<q.total and not q.accept then
        if not q.ready then
            q.ready=true
            attempt("team ready",function() notifyPeers(s,readyText) end)
            attempt("hide tracker",function() hideHint(s) end)
        end
        attempt("offer vote",function() offerVote(s) end)
        return
    end
    closeVote(s)
    q.finished=true
    local elapsed=math.max(0,math.floor(now-q.first))
    local rows,msg=summary(q,heads,outside,("%02d:%02d"):format(elapsed//60,elapsed%60))
    log("incident complete "..n.." head="..heads.." seconds="..elapsed)
    attempt("hide tracker",function() hideHint(s) end)
    if s.players and #s.players>1 and valid(s.p) then contribution(s,s.p) end
    if s.stats then s.result=totals(s) end
    q.finalMessage=msg
    attempt("team summary",function()
        finishPeers(s,q)
    end)
    showReport(s,rows)
end

local function stop()
    local s=S
    S=nil
    if not s or not station(s.w) then return end
    attempt("hide tracker",function() hideHint(s) end)
    s.nextCry=nil
    closeVote(s)
    clearReport(s)
    if not valid(U.GetGameplayStatics():GetGameMode(s.w)) then return end
    for _,r in pairs(s.low) do
        attempt("restore low zone",function()
            if valid(r.zone) then
                r.zone.bForceLowReadyWhileAimingAt=r.aim
                r.zone.bForceLowReadyWhileInside=r.inside
            end
        end)
    end
    for _,r in pairs(s.zones) do
        attempt("restore range",function() if valid(r.box) then r.box:SetBoxExtent(r.old,true) end end)
    end
    for _,r in pairs(s.records) do attempt("restore",function() restore(s,r) end) end
    releaseChannels(s)
    restoreProps(s)
    if valid(s.gs) and s.disabled==true then s.gs.bDisableEquipment=true end
    if host(s.w,s.pc,s.p) then
        if s.ready==true then s.p:SetForceLowReady(true) end
        if s.unarmed==true then s.p:SetUnarmedState(true) end
    end
    for _,item in pairs(s.joined or {}) do attempt("restore peer",function() restorePeer(s,item) end) end
    log("stopped")
end
local function start(slot)
    local w,pc,p=current()
    if not w then return end
    if S and not same(S.p,p) then stop() end
    local s=S or {w=w,pc=pc,p=p,epoch=epoch,records={},targets={},zones={},reported={},low={},players={p},ammo={},shots={},nextPlayers=0,nextRefresh=0,nextScan=0}
    s.cap=s.cap or attempt("capabilities",capabilities) or {}
    attempt("scan",function() scan(s);evaluate(s,time(w)) end)
    if slot==0 then log(S and "range active" or "F8 / F9 to activate");return end
    if not (s.cap.rag or (s.cap.death and valid(s.cap.torso))) then log("Animation unavailable, weapons still enabled") end
    hook("ReadyOrNotCharacter:OnEquippedWeaponFire")
    hook("BaseMagazineWeapon:Multicast_OnFire")
    hook("BaseMagazineWeapon:Multicast_PerformHitscan")
    if not next(hooks) then log("No fire callbacks available") end
    if not S then
        s.gs=U.GetGameplayStatics():GetGameState(w)
        s.disabled=valid(s.gs) and s.gs.bDisableEquipment
        s.unarmed=p.bIsUnarmed
        s.ready=p.bForceLowReady
        S=s
    end
    attempt("low zones",function() releaseZones(s) end)
    attempt("players",function() players(s) end)
    attempt("ranges",function() ranges(s) end)
    unlock(s)
    unlockPeers(s)
    if slot==1 then p:EquipPrimaryItem() elseif slot==2 then p:EquipSecondaryItem() end
    log("host enabled slot="..slot)
    ExecuteInGameThreadWithDelay(900,function()
        if S~=s then return end
        attempt("weapon diagnostic",function()
            if not host(s.w,s.pc,s.p) then return end
            local eq=p:GetEquippedWeapon()
            log(("equipped=%s unarmed=%s forcedLowReady=%s"):format(valid(eq) and name(eq) or "none",tostring(p.bIsUnarmed),tostring(p.bForceLowReady)))
        end)
    end)
end
local function refreshStation(s,choice)
    s.nextCry=nil
    clearReport(s)
    for _,r in pairs(s.records) do attempt("reset NPC",function() restore(s,r) end) end
    releaseChannels(s)
    restoreProps(s)
    s.records={};s.targets={};s.channels={};s.shots={};s.ammo={};s.reported={}
    for _,item in pairs(s.joined or {}) do item.delivery=nil end
    s.stats=nil;s.result=nil;s.batch=nil;s.recheck=nil
    s.report=nil;s.firstHit=nil;s.lastHit=nil;s.count=nil;s.nextScan=0
    attempt("team reset",function() notifyPeers(s,"警局陷落 | 警局已刷新") end)
    log("station reset choice="..choice)
end
local function updateRating(a,dt)
    local m=a.meter
    if not valid(m) then return end
    local r=a.rows.rating
    local pct=math.min(1,math.max(0,(dt-0.55)/2.6))
    local displayed=math.floor(r.points*(1-(1-pct)^2)+0.5)
    if valid(m.txt_Score) then m.txt_Score:SetText(FText(tostring(displayed))) end
    local letter=m.txt_Grade
    letter:SetText(FText(r.grade:sub(1,1)))
    if dt>=3.1 then
        local fade=math.min(1,(dt-3.1)/0.42)
        if valid(m.GradeCanvas) then m.GradeCanvas:SetVisibility(3);m.GradeCanvas:SetRenderOpacity(1) end
        letter:SetVisibility(3);letter:SetRenderOpacity(fade)
        letter:SetRenderScale({X=1,Y=1})
        if valid(m.txt_PlusMinus) and r.grade=="A+" then
            m.txt_PlusMinus:SetText(FText("+"));m.txt_PlusMinus:SetVisibility(3);m.txt_PlusMinus:SetRenderOpacity(fade)
        end
    end
    if valid(m.txt_Unresolved) then m.txt_Unresolved:SetVisibility(1) end
    if r.grade~="A+" and valid(m.txt_PlusMinus) then m.txt_PlusMinus:SetVisibility(1) end
    if dt>=3.1 then
        attempt("rating color",function()
            letter:SetColorAndOpacity(m.txt_Score.ColorAndOpacity)
            if r.grade=="A+" then m.txt_PlusMinus:SetColorAndOpacity(m.txt_Score.ColorAndOpacity) end
        end)
    end
    attempt("rating arc",function()
        if valid(m.ProgressDynMat) then m.ProgressDynMat:SetScalarParameterValue(FName("Progress"),displayed/10000) end
    end)
end
local function animate(s,now)
    local a=s.roll
    if not valid(a.menu) or not a.menu:IsInViewport() then
        if s.guest then clearReport(s) else refreshStation(s,"menu closed") end
        return
    end
    local dt=now-a.start
    if a.returnAt and now>=a.returnAt then
        a.returnAt=nil
        log("station return request")
        a.retryAt=now+2
        attempt("restart station",function() a.menu:RestartMission() end)
        return
    end
    if a.retryAt and now>=a.retryAt then refreshStation(s,"return");return end
    if dt>0.45 and not a.checked then
        a.checked=true
        attempt("native details",function() stationDetails(s,a) end)
    end
    if a.meter and dt>=(a.nextGrade or 0) then
        a.nextGrade=dt+(dt<8 and 0.03 or 0.35)
        attempt("rating update",function() updateRating(a,dt) end)
    end
    if dt>3 and a.completion and not a.corrected then
        attempt("native count",function()
            local box=a.scorePanel.VB_ScoreList
            if not valid(box) then box=a.scorePanel.VB_Scores end
            if not valid(box) or box:GetChildrenCount()==0 then return end
            local u=box:GetChildAt(0)
            if valid(u.txt_ScoreCount) and valid(u.txt_ScoreName) then
                u.txt_ScoreName:SetText(FText("任务目标"))
                u.txt_ScoreCount:SetText(FText(a.completion))
                u.txt_ScoreValue:SetText(FText(tostring(a.rows.rating.points)))
                a.corrected=true
            end
        end)
    end
    if a.details then
        for i,u in ipairs(a.details) do
            if valid(u) then u:SetRenderOpacity(math.min(1,math.max(0,(dt-0.2-i*0.42)/0.32))) end
        end
        if dt>1+#a.details*0.42 then a.details=nil end
    end
end
local function acceptVote(s)
    if not s or s.rows or not s.report or not s.report.ready or s.report.finished then return end
    if not host(s.w,s.pc,s.p) or s.pc.bShowMouseCursor or s.p:IsTabletFocused() then return end
    s.report.accept=true
    s.nextScan=0
    log("Y accepted")
end
if Key.Y then RegisterKeyBind(Key.Y,function()
    ExecuteInGameThread(function() attempt("vote input",function() acceptVote(S) end) end)
end) end
local function tick()
    local s=S
    if not s then return end
    if not host(s.w,s.pc,s.p) then stop();return end
    local now=time(s.w)
    if s.batch or s.recheck then attempt("scene batch",function() pumpScene(s,now) end) end
    if now>=s.nextPlayers then
        s.nextPlayers=now+1
        attempt("players",function() players(s);syncJoins(s) end)
        if s.report and s.report.finalMessage then attempt("report delivery",function() finishPeers(s,s.report) end) end
        if not s.roll then attempt("low zones",function() releaseZones(s) end) end
    end
    if s.roll then
        local ok,err=pcall(animate,s,now)
        if not ok then log("animation failed "..tostring(err));clearReport(s) end
        return
    end
    if s.report and s.report.ready and not s.report.finished and not s.report.accept then
        attempt("poll Y",function()
            local key={KeyName=FName("Y")}
            local down=s.pc:IsInputKeyDown(key)
            if (down and not s.yDown) or s.pc:WasInputKeyJustPressed(key) then acceptVote(s) end
            s.yDown=down
        end)
    end
    if s.closeAt then
        if now>=s.closeAt or attempt("return key",function()
            return s.pc:WasInputKeyJustPressed({KeyName=FName("SpaceBar")})
        end) then clearReport(s);log("score dismissed") end
    end
    for _,ch in pairs(s.channels or {}) do
        if ch.untilTime and now<ch.untilTime and now>=(ch.next or 0) then
            ch.next=now+0.095
            if valid(ch.actor) then ch.actor:ForceNetUpdate() end
        end
    end
    if now>=(s.nextPeerUnlock or 0) then
        s.nextPeerUnlock=now+0.25
        unlockPeers(s)
    end
    if now>=(s.hintAt or 0) then
        s.hintAt=now+0.4
        attempt("tracker",function() hint(s,now) end)
    end
    for _,p in ipairs(s.players) do attempt("round count",function() sample(s,now,p) end) end
    if now>=s.nextScan then
        s.nextScan=now+2
        attempt("range refresh",function() ranges(s) end)
        attempt("scene refresh",function() scan(s);evaluate(s,now) end)
    end
    if now>=s.nextRefresh then
        s.nextRefresh=now+0.045
        attempt("weapon state",function() unlock(s) end)
    end
    for _,r in pairs(s.records) do
        if r.cry and now>=r.cry.at then
            local c=r.cry;r.cry=nil
            if now-c.at<0.6 then attempt("voice",function() sound(s,c.key,c.pos) end) end
        end
        if r.speech and now>=(r.nextMute or 0) then
            r.nextMute=now+0.25;attempt("mute dialogue",function() stopSpeech(r) end)
        end
        if r.fall then attempt("landing",function() landing(s,r,now) end) end
        if r.proxy and not valid(r.proxy) then
            rollback(s,r,"stand-in removed")
        elseif r.phase~="done" and now>=r.due then
            local ok,err=pcall(function()
                if r.phase=="waiting" then dispatch(s,r) end
                if r.phase=="physics" and now>=r.due then physics(s,r) end
            end)
            if not ok then rollback(s,r,err) end
        end
    end
end
local function bind(k,slot)
    RegisterKeyBind(k,function()
        ExecuteInGameThread(function()
            local ok,err=pcall(function() if slot<0 then suspended=true;stop() else if slot>0 then suspended=false end;start(slot) end end)
            if not ok then log("key error "..tostring(err)) end
        end)
    end)
end
RegisterLoadMapPreHook(function()
    remote=nil;epoch.live=false;epoch={live=true};S=nil;warnings={};suspended=false
end)
local reportSerial=0
local function listen()
    if hooks.peer then return end
    local f=StaticFindObject(PLAYER..":Client_SendToast")
    if not valid(f) or (f:GetFunctionFlags() & 0x01000040)~=0x01000040 then return end
    local id=RegisterHook(PLAYER..":Client_SendToast",function(ctx,arg)
        attempt("report receive",function()
            local p=ctx:get()
            if not valid(p) or p:HasAuthority() or not p:IsLocallyControlled() then return end
            local w=p:GetWorld()
            if not station(w) then return end
            local v=arg:get()
            local msg=type(v)=="string" and v or v:ToString()
            local rows=parseSummary(msg)
            if not rows and msg~="警局陷落 | 警局已刷新" then return end
            local currentEpoch=epoch
            reportSerial=reportSerial+1
            local serial=reportSerial
            ExecuteInGameThreadWithDelay(rows and 650 or 1,function()
                if not currentEpoch.live or serial~=reportSerial or not station(w) then return end
                if remote then clearReport(remote);remote=nil end
                local pc=U.GetGameplayStatics():GetPlayerController(w,0)
                if rows and valid(pc) and same(pc.Pawn,p) then
                    remote={p=p,w=w,pc=pc,guest=true}
                    showReport(remote,rows)
                end
            end)
        end)
    end)
    hooks.peer=id
    log("team report listener "..tostring(id))
end
local idle=0
LoopInGameThreadWithDelay(50,function()
    if remote then
        if not station(remote.w) then remote=nil
        elseif remote.roll then
            local ok,err=pcall(animate,remote,time(remote.w))
            if not ok then log("peer display failed "..tostring(err));clearReport(remote) end
        elseif not remote.closeAt or time(remote.w)>=remote.closeAt then clearReport(remote);remote=nil end
    end
    if S then
        attempt("update",tick)
    elseif not suspended then
        idle=idle+1
        if idle>=15 then
            idle=0
            attempt("activate",function()
                local w=activeWorld()
                if not station(w) or time(w)<1.4 then return end
                local pc=U.GetGameplayStatics():GetPlayerController(w,0)
                if valid(pc) and valid(pc.Pawn) and not pc.Pawn:HasAuthority() then attempt("team listener",listen) end
                if valid(pc) and host(w,pc,pc.Pawn) and valid(pc.Pawn:GetEquippedItem()) then start(3) end
            end)
        end
    end
    return false
end)
bind(Key.F7,0);bind(Key.F8,1);bind(Key.F9,2);bind(Key.F10,-1)
log("automatic in station | F7 audit | F8 primary | F9 secondary | F10 restore")
