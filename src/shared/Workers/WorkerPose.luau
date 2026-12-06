--[[
	WorkerPose: a Golem Worker's poses as plain maths (WorkerBuilder's golem;
	WorkerController moves the parts with one BulkMoveTo, the previews set
	them). Pure: CFrames only.

	rig(model) remembers every part's offset from the golem's Root (its
	pivot between the feet) and its Group (WorkerBuilder: Body, Head, ArmL,
	ArmR, LegL, LegR, Sack). frames(rig, root, pose, t) gives each part's
	CFrame for a pose at time `t` (seconds):
	  "Idle"  a slow breathing bob, the arms swaying a little
	  "Walk"  heavy steps: legs and arms swing, the body bobs on every step
	  "Mine"  both fists raised over the head and slammed down in front, the
	          body leaning in (impact at MineImpact of every MineCycle)
	  "Wait"  like Idle, but slower and lower (it sits back, relaxed)
]]

local WorkerPose = {}

export type Pose = "Idle" | "Walk" | "Mine" | "Wait"
export type Rig = {
	Model: Model,
	Parts: { BasePart },
	Offsets: { CFrame },
	Groups: { string },
}

WorkerPose.StepRate = 0.8 -- full walk cycles a second (two steps)
WorkerPose.MineCycle = 1.25 -- seconds of one raise-and-slam
WorkerPose.MineImpact = 0.68 -- where in the cycle the fists hit (0..1)

-- pivots in the golem's own space (WorkerBuilder's proportions)
local HIP_L = CFrame.new(-1.0, 3.05, 0)
local HIP_R = CFrame.new(1.0, 3.05, 0)
local SHOULDER_L = CFrame.new(-2.6, 5.7, 0)
local SHOULDER_R = CFrame.new(2.6, 5.7, 0)
local WAIST = CFrame.new(0, 3.3, 0)
local NECK = CFrame.new(0, 5.95, -0.15)

local function about(pivot: CFrame, rotation: CFrame): CFrame
	return pivot * rotation * pivot:Inverse()
end

local function smooth(x: number): number
	local t = math.clamp(x, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Every part's offset from the golem's Root, as built (the Root at the origin).
function WorkerPose.rig(model: Model): Rig
	local root = model.PrimaryPart
	local base = if root then root.CFrame else CFrame.new()
	local parts: { BasePart } = {}
	local offsets: { CFrame } = {}
	local groups: { string } = {}
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			table.insert(offsets, base:ToObjectSpace(d.CFrame))
			local group = d:GetAttribute("Group")
			table.insert(groups, if type(group) == "string" then group else "Body")
		end
	end
	return { Model = model, Parts = parts, Offsets = offsets, Groups = groups }
end

-- The arm angle (radians, + = forward and up) of the "Mine" pose at cycle point `c` (0..1).
function WorkerPose.mineArm(c: number): number
	local rest, top, hit = 0.15, 2.5, 0.55
	if c < 0.55 then
		return rest + (top - rest) * smooth(c / 0.55)
	elseif c < WorkerPose.MineImpact then
		return top + (hit - top) * smooth((c - 0.55) / (WorkerPose.MineImpact - 0.55))
	elseif c < 0.8 then
		return hit
	end
	return hit + (rest - hit) * smooth((c - 0.8) / 0.2)
end

-- The group transforms (in the golem's space) of a pose at time t.
function WorkerPose.groups(pose: Pose | string, t: number): { [string]: CFrame }
	local body: CFrame, head: CFrame, armL: CFrame, armR: CFrame, legL: CFrame, legR: CFrame
	if pose == "Walk" then
		local phase = t * math.pi * 2 * WorkerPose.StepRate
		local swing = math.sin(phase)
		local bob = math.abs(math.sin(phase)) * 0.18
		body = CFrame.new(0, bob, 0) * about(WAIST, CFrame.Angles(-0.06, 0, swing * 0.04))
		head = body * about(NECK, CFrame.Angles(0, swing * 0.05, 0))
		armL = body * about(SHOULDER_L, CFrame.Angles(-swing * 0.35, 0, 0))
		armR = body * about(SHOULDER_R, CFrame.Angles(swing * 0.35, 0, 0))
		legL = CFrame.new(0, bob * 0.5, 0) * about(HIP_L, CFrame.Angles(swing * 0.45, 0, 0))
		legR = CFrame.new(0, bob * 0.5, 0) * about(HIP_R, CFrame.Angles(-swing * 0.45, 0, 0))
	elseif pose == "Mine" then
		local c = (t % WorkerPose.MineCycle) / WorkerPose.MineCycle
		local arm = WorkerPose.mineArm(c)
		-- the body leans into the slam
		local lean = if c >= 0.55 and c < 0.9 then 0.22 * math.sin((c - 0.55) / 0.35 * math.pi) else 0
		body = about(WAIST, CFrame.Angles(lean, 0, 0)) * CFrame.new(0, -lean * 0.6, 0)
		head = body * about(NECK, CFrame.Angles(lean * 0.6, 0, 0))
		armL = body * about(SHOULDER_L, CFrame.Angles(arm, 0, 0.08))
		armR = body * about(SHOULDER_R, CFrame.Angles(arm, 0, -0.08))
		legL = CFrame.new()
		legR = CFrame.new()
	else
		local slow = if pose == "Wait" then 0.9 else 1.6
		local depth = if pose == "Wait" then 0.1 else 0.06
		local breath = math.sin(t * slow)
		body = CFrame.new(0, breath * depth - (if pose == "Wait" then 0.08 else 0), 0)
		head = body * about(NECK, CFrame.Angles(breath * 0.03, math.sin(t * 0.4) * 0.12, 0))
		armL = body * about(SHOULDER_L, CFrame.Angles(math.sin(t * slow + 1) * 0.05, 0, 0.02))
		armR = body * about(SHOULDER_R, CFrame.Angles(math.sin(t * slow + 1.4) * 0.05, 0, -0.02))
		legL = CFrame.new()
		legR = CFrame.new()
	end
	return { Body = body, Sack = body, Head = head, ArmL = armL, ArmR = armR, LegL = legL, LegR = legR }
end

-- Every part's CFrame for `pose` at time `t` with the golem's Root at `root` (into `out` when given).
function WorkerPose.frames(rig: Rig, root: CFrame, pose: Pose | string, t: number, out: { CFrame }?): { CFrame }
	local frames = out or {}
	local groups = WorkerPose.groups(pose, t)
	for i, offset in rig.Offsets do
		local g = groups[rig.Groups[i]] or groups.Body
		frames[i] = root * g * offset
	end
	return frames
end

return WorkerPose
