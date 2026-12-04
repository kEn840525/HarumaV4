--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local prediction = (function()



local module: {
	[any]: any,
} = {}

local eps = 1e-9

local function isZero(d: number): boolean
	return d > -eps and d < eps
end

local function cuberoot(x: number): number
	return (x > 0) and math.pow(x, 1 / 3) or -math.pow(math.abs(x), 1 / 3)
end

local function solveQuadric(c0: number, c1: number, c2: number): { number }
	local p = c1 / (2 * c0)
	local q = c2 / c0
	local D = p * p - q

	if isZero(D) then
		return { -p }
	elseif D < 0 then
		return {}
	else
		local sqrt_D = math.sqrt(D)
		return { sqrt_D - p, -sqrt_D - p }
	end
end

local function solveCubic(c0: number, c1: number, c2: number, c3: number): { number }
	local A = c1 / c0
	local B = c2 / c0
	local C = c3 / c0

	local sq_A = A * A
	local p = (1 / 3) * (-(1 / 3) * sq_A + B)
	local q = 0.5 * ((2 / 27) * A * sq_A - (1 / 3) * A * B + C)

	local cb_p = p * p * p
	local D = q * q + cb_p
	local s0: any, s1: any, s2: any
	local num = 0

	if isZero(D) then
		if isZero(q) then
			s0 = 0
			num = 1
		else
			local u = cuberoot(-q)
			s0 = 2 * u
			s1 = -u
			num = 2
		end
	elseif D < 0 then
		local phi = (1 / 3) * math.acos(-q / math.sqrt(-cb_p))
		local t = 2 * math.sqrt(-p)
		s0 = t * math.cos(phi)
		s1 = -t * math.cos(phi + math.pi / 3)
		s2 = -t * math.cos(phi - math.pi / 3)
		num = 3
	else
		local sqrt_D = math.sqrt(D)
		local u = cuberoot(sqrt_D - q)
		local v = -cuberoot(sqrt_D + q)
		s0 = u + v
		num = 1
	end

	local sub = (1 / 3) * A
	local out = {}
	if num > 0 then
		out[#out + 1] = s0 - sub
	end
	if num > 1 then
		out[#out + 1] = s1 - sub
	end
	if num > 2 then
		out[#out + 1] = s2 - sub
	end
	return out
end

function module.solveQuartic(c0: number, c1: number, c2: number, c3: number, c4: number): any
	local s0: any
	local s1: any
	local s2: any
	local s3: any

	local coeffs = { 0, 0, 0, 0 }
	local z: any, u: any, v: any, sub: any
	local A: any, B: any, C: any, D: any
	local sq_A: any, p: any, q: any, r: any
	local num = 0

	A = c1 / c0
	B = c2 / c0
	C = c3 / c0
	D = c4 / c0

	sq_A = A * A
	p = -0.375 * sq_A + B
	q = 0.125 * sq_A * A - 0.5 * A * B + C
	r = -(3 / 256) * sq_A * sq_A + 0.0625 * sq_A * B - 0.25 * A * C + D

	if isZero(r) then
		coeffs[3] = q
		coeffs[2] = p
		coeffs[1] = 0
		coeffs[0] = 1

		local results = solveCubic(coeffs[0], coeffs[1], coeffs[2], coeffs[3])
		num = #results
		s0, s1, s2 = results[1], results[2], results[3]
	else
		coeffs[3] = 0.5 * r * p - 0.125 * q * q
		coeffs[2] = -r
		coeffs[1] = -0.5 * p
		coeffs[0] = 1

		do local results = solveCubic(coeffs[0], coeffs[1], coeffs[2], coeffs[3]); s0, s1, s2 = results[1], results[2], results[3] end
		z = s0

		u = z * z - r
		v = 2 * z - p

		if isZero(u) then
			u = 0
		elseif u > 0 then
			u = math.sqrt(u)
		else
			return nil
		end
		if isZero(v) then
			v = 0
		elseif v > 0 then
			v = math.sqrt(v)
		else
			return nil
		end

		coeffs[2] = z - u
		coeffs[1] = q < 0 and -v or v
		coeffs[0] = 1

		do
			local results = solveQuadric(coeffs[0], coeffs[1], coeffs[2])
			num = #results
			s0, s1 = results[1], results[2]
		end

		coeffs[2] = z + u
		coeffs[1] = q < 0 and v or -v
		coeffs[0] = 1

		if num == 0 then
			local results = solveQuadric(coeffs[0], coeffs[1], coeffs[2])
			num = num + #results
			s0, s1 = results[1], results[2]
		end
		if num == 1 then
			local results = solveQuadric(coeffs[0], coeffs[1], coeffs[2])
			num = num + #results
			s1, s2 = results[1], results[2]
		end
		if num == 2 then
			local results = solveQuadric(coeffs[0], coeffs[1], coeffs[2])
			num = num + #results
			s2, s3 = results[1], results[2]
		end
	end

	sub = 0.25 * A
	if num > 0 then
		s0 = s0 - sub
	end
	if num > 1 then
		s1 = s1 - sub
	end
	if num > 2 then
		s2 = s2 - sub
	end
	if num > 3 then
		s3 = s3 - sub
	end

	return { s3, s2, s1, s0 }
end

local function finiteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function interceptResidual(
	relativePosition: Vector3,
	relativeVelocity: Vector3,
	halfRelativeAcceleration: Vector3,
	speed: number,
	time: number
): number
	local offset = relativePosition + relativeVelocity * time + halfRelativeAcceleration * (time * time)
	return offset:Dot(offset) - (speed * speed * time * time)
end

function module.SolveIntercept(
	origin: Vector3,
	projectileSpeed: number,
	projectileAcceleration: Vector3,
	targetPosition: Vector3,
	targetVelocity: Vector3,
	targetAcceleration: Vector3,
	minimumTime,
	maximumTime,
	preferHigh: boolean?
): any
	if typeof(origin) ~= "Vector3" or typeof(projectileAcceleration) ~= "Vector3"
		or typeof(targetPosition) ~= "Vector3" or typeof(targetVelocity) ~= "Vector3"
		or typeof(targetAcceleration) ~= "Vector3" or not finiteNumber(projectileSpeed)
		or projectileSpeed <= eps then
		return nil
	end

	local min_t = math.max(tonumber(minimumTime) or 0, eps)
	local max_t = tonumber(maximumTime) or 10
	if not finiteNumber(max_t) or max_t < min_t then
		return nil
	end
	local want_high = preferHigh == true

	local relativePosition = targetPosition - origin
	local halfRelativeAcceleration = (targetAcceleration - projectileAcceleration) * 0.5
	local bestTime: number? = nil
	local function acceptRoot(root: number)
		if not finiteNumber(root) or root < min_t or root > max_t then
			return
		end
		local residual = math.abs(interceptResidual(
			relativePosition,
			targetVelocity,
			halfRelativeAcceleration,
			projectileSpeed,
			root
		))
		local scale = math.max(projectileSpeed * projectileSpeed * root * root, 1)
		if residual <= math.max(0.05, scale * 0.001) then
			if not bestTime then
				bestTime = root
			elseif want_high then
				if root > bestTime then
					bestTime = root
				end
			elseif root < bestTime then
				bestTime = root
			end
		end
	end

	local c4 = halfRelativeAcceleration:Dot(halfRelativeAcceleration)
	local c3 = 2 * targetVelocity:Dot(halfRelativeAcceleration)
	local c2 = targetVelocity:Dot(targetVelocity)
		+ 2 * relativePosition:Dot(halfRelativeAcceleration)
		- projectileSpeed * projectileSpeed
	local c1 = 2 * relativePosition:Dot(targetVelocity)
	local c0 = relativePosition:Dot(relativePosition)
	if math.abs(c4) > eps then
		local roots = module.solveQuartic(c4, c3, c2, c1, c0)
		if roots then
			for _, root in roots do
				acceptRoot(root)
			end
		end
	elseif math.abs(c2) > eps then
		local discriminant = c1 * c1 - 4 * c2 * c0
		if discriminant >= 0 then
			local squareRoot = math.sqrt(discriminant)
			acceptRoot((-c1 - squareRoot) / (2 * c2))
			acceptRoot((-c1 + squareRoot) / (2 * c2))
		end
	elseif math.abs(c1) > eps then
		acceptRoot(-c0 / c1)
	end

	
	
	if not bestTime then
		local steps = 96
		local previousTime = min_t
		local previousValue = interceptResidual(
			relativePosition,
			targetVelocity,
			halfRelativeAcceleration,
			projectileSpeed,
			previousTime
		)
		for step = 1, steps do
			local currentTime = min_t + ((max_t - min_t) * step / steps)
			local currentValue = interceptResidual(
				relativePosition,
				targetVelocity,
				halfRelativeAcceleration,
				projectileSpeed,
				currentTime
			)
			if currentValue <= 0 and previousValue > 0 then
				local low, high = previousTime, currentTime
				for _ = 1, 28 do
					local middle = (low + high) * 0.5
					if interceptResidual(relativePosition, targetVelocity, halfRelativeAcceleration, projectileSpeed, middle) > 0 then
						low = middle
					else
						high = middle
					end
				end
				acceptRoot(high)
				break
			end
			previousTime, previousValue = currentTime, currentValue
		end
	end
	if not bestTime then
		return nil
	end
	local hit_time: number = bestTime

	local displacement = relativePosition
		+ targetVelocity * hit_time
		+ halfRelativeAcceleration * (hit_time * hit_time)
	if displacement.Magnitude <= eps then
		return nil
	end
	local initialVelocity = displacement / hit_time
	return {
		AimPosition = origin + initialVelocity,
		FlightTime = hit_time,
		ImpactPosition = targetPosition
			+ targetVelocity * hit_time
			+ targetAcceleration * (0.5 * hit_time * hit_time),
		InitialVelocity = initialVelocity,
	}
end















local function predictVertical(
	ground_y: number,
	current_y: number,
	vy: number,
	jump_impulse: number,
	holding_jump: boolean,
	gravity: number,
	t: number
): number
	local g = gravity
	local j = math.max(jump_impulse, 1)
	local apex = j * j / (2 * g)
	local period = 2 * j / g

	local rise = math.clamp(current_y - ground_y, 0, apex)
	if rise < 0.5 and math.abs(vy) < 5 then
		
		
		
		return current_y
	end

	
	
	
	local sqrt_term = math.sqrt(math.max(j * j - 2 * g * rise, 0))
	local phase: number
	if vy >= 0 then
		
		phase = (j - sqrt_term) / g
	else
		
		phase = (j + sqrt_term) / g
	end

	local cycle_t = phase + t
	if holding_jump then
		
		
		local tau = cycle_t % period
		return ground_y + j * tau - 0.5 * g * tau * tau
	end

	
	
	if cycle_t >= period then
		return ground_y
	end
	return ground_y + j * cycle_t - 0.5 * g * cycle_t * cycle_t
end





local Prediction = {
	ready = true,
}


local function v3(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

local function to_v3(v: any): Vector3?
	if typeof(v) == "Vector3" then
		return v
	end
	if type(v) == "table" and finiteNumber(v.x) and finiteNumber(v.y) and finiteNumber(v.z) then
		return Vector3.new(v.x, v.y, v.z)
	end
	return nil
end























function Prediction.solve(self: typeof(Prediction), input: BallisticInput): BallisticSolution?
	local origin = to_v3(input.origin)
	local target_position = to_v3(input.target_position)
	local target_velocity = to_v3(input.target_velocity)
	if not origin or not target_position or not target_velocity then
		return nil
	end
	local muzzle = input.muzzle_velocity
	if not finiteNumber(muzzle) or muzzle <= eps then
		return nil
	end

	local projectile_accel = v3(0, -input.gravity, 0)

	
	
	local target_gravity: number = input.extra_gravity or input.gravity

	
	
	local target_acc = to_v3(input.target_acceleration) or v3(0, 0, 0)

	local min_t = 0.001
	local max_t = input.max_time or 10

	local aim_height = input.aim_height or 0
	local ground_y: number = input.target_ground_y or (target_position.Y - aim_height)

	local prefer_high = input.prefer_high == true

	local has_motion = input.target_in_air == true
		or input.target_holding_jump == true
		or input.target_jump_impulse ~= nil

	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	local target_accel = v3(0, -target_gravity, 0) + target_acc
	local solution = module.SolveIntercept(
		origin,
		muzzle,
		projectile_accel,
		target_position,
		target_velocity,
		target_accel,
		min_t,
		max_t,
		prefer_high
	)
	if not solution then
		return nil
	end

	if has_motion then
		
		local t = solution.FlightTime
		local jump_impulse = input.target_jump_impulse or 1
		local holding = input.target_holding_jump == true

		local root_y = predictVertical(
			ground_y,
			target_position.Y - aim_height,
			target_velocity.Y,
			jump_impulse,
			holding,
			target_gravity,
			t
		)
		local baked = v3(
			target_position.X + target_velocity.X * t + 0.5 * target_acc.X * t * t,
			root_y + aim_height,
			target_position.Z + target_velocity.Z * t + 0.5 * target_acc.Z * t * t
		)
		local corrected = module.SolveIntercept(
			origin,
			muzzle,
			projectile_accel,
			baked,
			v3(0, 0, 0),
			v3(0, 0, 0),
			min_t,
			max_t,
			prefer_high
		)
		if corrected then
			solution = corrected
		end
	end

	local dir = solution.InitialVelocity.Unit
	return {
		direction = { x = dir.X, y = dir.Y, z = dir.Z },
		velocity = {
			x = solution.InitialVelocity.X,
			y = solution.InitialVelocity.Y,
			z = solution.InitialVelocity.Z,
		},
		impact = {
			x = solution.ImpactPosition.X,
			y = solution.ImpactPosition.Y,
			z = solution.ImpactPosition.Z,
		},
		time = solution.FlightTime,
		valid = true,
	}
end




















function Prediction.solveFlat(self: typeof(Prediction), input: BallisticInput): BallisticSolution?
	local origin = to_v3(input.origin)
	local target_position = to_v3(input.target_position)
	if not origin or not target_position then
		return nil
	end
	local speed = input.muzzle_velocity
	local g = input.gravity
	if not finiteNumber(speed) or speed <= eps or not finiteNumber(g) or g <= 0 then
		return nil
	end
	local max_t = input.max_time or 10
	local lead = to_v3(input.target_velocity) or v3(0, 0, 0)

	
	local t = math.clamp((target_position - origin).Magnitude / speed, 0.001, max_t)
	local vel: Vector3? = nil

	for _ = 1, 5 do
		
		local p = v3(
			target_position.X + lead.X * t,
			target_position.Y,
			target_position.Z + lead.Z * t
		)
		local d = p - origin
		local dist_xy = math.sqrt(d.X * d.X + d.Z * d.Z)

		if dist_xy < 0.01 then
			
			local dy = d.Y
			vel = v3(0, dy >= 0 and speed or -speed, 0)
			t = math.max(math.abs(dy) / speed, 0.001)
			break
		end

		
		
		local A = g * dist_xy * dist_xy / (2 * speed * speed)
		local B = -dist_xy
		local C = d.Y + A
		local disc = B * B - 4 * A * C
		if disc < 0 then
			return nil 
		end
		
		
		
		
		
		
		
		
		local tan = (-B - math.sqrt(disc)) / (2 * A)
		if not finiteNumber(tan) then
			local tan2 = (-B + math.sqrt(disc)) / (2 * A)
			if not finiteNumber(tan2) then
				return nil
			end
			tan = tan2
		end
		local cos = 1 / math.sqrt(1 + tan * tan)
		local dir = v3(d.X, 0, d.Z)
		if dir.Magnitude > 0.001 then
			dir = dir.Unit
		end
		local next_t = dist_xy / (speed * cos)
		if next_t > max_t then
			return nil
		end
		vel = v3(dir.X * speed * cos, speed * tan * cos, dir.Z * speed * cos)
		if math.abs(next_t - t) < 0.001 then
			t = next_t
			break
		end
		t = next_t
	end

	if not vel then
		
		
		
		
		
		
		
		local min_t = 0.001
		local steps = 96
		local prev_t = min_t
		local r = target_position - origin
		local function residual(tt: number): number
			local p = v3(r.X + lead.X * tt, r.Y, r.Z + lead.Z * tt)
			return p:Dot(p) - (speed * speed * tt * tt)
		end
		local prev_v = residual(prev_t)
		for step = 1, steps do
			local cur_t = min_t + ((max_t - min_t) * step / steps)
			local cur_v = residual(cur_t)
			if cur_v <= 0 and prev_v > 0 then
				local lo, hi = prev_t, cur_t
				for _ = 1, 28 do
					local mid = (lo + hi) * 0.5
					if residual(mid) > 0 then
						lo = mid
					else
						hi = mid
					end
				end
				local hit_t = hi
				local disp = v3(r.X + lead.X * hit_t, r.Y, r.Z + lead.Z * hit_t)
				if disp.Magnitude > 0.001 then
					vel = disp / hit_t
					t = hit_t
					break
				end
			end
			prev_t, prev_v = cur_t, cur_v
		end
	end

	if not vel then
		return nil
	end
	local dir_unit = vel.Unit
	return {
		direction = { x = dir_unit.X, y = dir_unit.Y, z = dir_unit.Z },
		velocity = { x = vel.X, y = vel.Y, z = vel.Z },
		impact = {
			x = target_position.X + lead.X * t,
			y = target_position.Y,
			z = target_position.Z + lead.Z * t,
		},
		time = t,
		valid = true,
	}
end

function Prediction.predictVertical(self: typeof(Prediction), input: any): number
	return predictVertical(
		input.ground_y,
		input.current_y,
		input.vy,
		input.jump_impulse,
		input.holding_jump,
		input.gravity,
		input.t
	)
end






function Prediction.predictPosition(self: typeof(Prediction), input: any): any
	local root = input.root_position
	local vel = input.smooth_velocity or input.velocity
	local acc = input.acceleration
	local offset_y = input.aim_y - root.Y
	local y = predictVertical(
		input.ground_y,
		root.Y,
		input.vy,
		input.jump_impulse,
		input.holding_jump,
		input.gravity,
		input.t
	)
	if acc then
		return {
			x = root.X + vel.X * input.t + 0.5 * acc.X * input.t * input.t,
			y = y + offset_y,
			z = root.Z + vel.Z * input.t + 0.5 * acc.Z * input.t * input.t,
		}
	end
	return {
		x = root.X + vel.X * input.t,
		y = y + offset_y,
		z = root.Z + vel.Z * input.t,
	}
end

return Prediction

    end)()
    return prediction
end
