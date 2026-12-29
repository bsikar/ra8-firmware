% SPDX-License-Identifier: MIT
% Copyright (c) 2026 Brighton Sikarskie
%
% First-principles Gaggia Classic E24 (SIN035R, 120 V / 60 Hz / 1,350 W)
% 108 mL lead-free brass boiler & ULKA EX5 60 Hz plant model (RA8FW-2082).
%
% Copy to an untracked .m file to execute in MATLAB / Simulink or GNU Octave:
%   cp espresso_plant_e24.matlab /tmp/espresso_plant_e24.m
%   matlab -batch "addpath('/tmp'); espresso_plant_e24"

function results = espresso_plant_e24()
    profiles = {'flat_9bar', 'blooming', 'londinium', 'turbo', 'dreamsteam'};
    results = struct();
    fprintf('=== Gaggia Classic E24 (SIN035R) MATLAB Plant Sweep ===\n');
    for i = 1:numel(profiles)
        name = profiles{i};
        s = simulate_e24_profile(name, true);
        results.(name) = s;
        fprintf('%-11s | ss_err=%.3f C | droop=%.3f C | P_peak=%.2f bar | yield=%.1f mL | T_peak=%.1f C\n', ...
            name, s.steady_state_error_max_c, s.shot_droop_c, ...
            s.peak_pressure_bar, s.total_yield_ml, s.peak_temp_c);
    end
end

function p = e24_plant_params()
    p.water_cp = 4186.0;
    p.water_rho_kg_per_ml = 0.001;
    p.water_h_fg = 2257000.0;
    p.brass_cp = 380.0;
    p.p_atm_bar = 1.01325;

    p.mains_v_rms = 120.0;
    p.mains_freq_hz = 60.0;
    p.heater_max_w = 1350.0;

    p.boiler_volume_ml = 108.0;
    p.brass_boiler_mass_kg = 1.10;
    p.grouphead_cap_j_k = 310.0;
    p.g_boiler_group = 6.5;
    p.g_boiler_amb = 0.32;
    p.g_group_amb = 0.45;
    p.heater_tau_s = 0.45;
    p.rtd_tau_s = 0.80;
    p.t_amb_c = 22.0;
    p.t_inlet_c = 20.0;

    p.steam_valve_coeff = 0.00018;

    p.ulka_q_free = 10.83;
    p.ulka_p_stall = 15.0;
    p.ulka_exp = 1.35;

    p.opv_crack_bar = 8.85;
    p.opv_conductance = 28.0;

    p.headspace_ml = 6.5;
    p.headspace_r = 0.45;
    p.puck_r = 1.65;
    p.puck_erosion_frac = 0.18;
    p.puck_erosion_vol = 45.0;
    p.vent_coeff = 18.0;
    p.c_hyd = 0.35;
end

function spec = profile_spec(name)
    switch name
        case 'flat_9bar'
            spec = struct('preheat_s', 25.0, 'active_s', 28.0, 'post_s', 2.0, 'puck_r', 1.65, 't_brew', 93.0);
        case 'blooming'
            spec = struct('preheat_s', 25.0, 'active_s', 34.0, 'post_s', 2.0, 'puck_r', 1.85, 't_brew', 93.0);
        case 'londinium'
            spec = struct('preheat_s', 25.0, 'active_s', 32.0, 'post_s', 2.0, 'puck_r', 1.70, 't_brew', 93.0);
        case 'turbo'
            spec = struct('preheat_s', 25.0, 'active_s', 16.0, 'post_s', 2.0, 'puck_r', 0.38, 't_brew', 92.0);
        case 'dreamsteam'
            spec = struct('preheat_s', 10.0, 'active_s', 55.0, 'post_s', 3.0, 'puck_r', 1.65, 't_brew', 93.0);
        otherwise
            error('Unknown profile: %s', name);
    end
end

function cmd = profile_command(name, spec, t_shot)
    cmd = struct('t_set', spec.t_brew, 'p_set', 0.0, 'pump_ff', 0.0, ...
        'solenoid', false, 'steam_open', false, 'dreamsteam', false);
    if t_shot < 0.0
        return;
    end
    if t_shot >= spec.active_s
        if strcmp(name, 'dreamsteam')
            cmd.t_set = 147.0;
        end
        return;
    end
    switch name
        case 'flat_9bar'
            cmd.p_set = 9.0; cmd.pump_ff = 0.85; cmd.solenoid = true;
        case 'blooming'
            cmd.solenoid = true;
            if t_shot < 4.0
                cmd.p_set = 2.5; cmd.pump_ff = 0.35;
            elseif t_shot < 12.0
                cmd.p_set = 0.0; cmd.pump_ff = 0.0;
            else
                frac = (t_shot - 12.0) / (spec.active_s - 12.0);
                cmd.p_set = 8.5 - 2.5 * frac;
                cmd.pump_ff = 0.72 - 0.15 * frac;
            end
        case 'londinium'
            cmd.solenoid = true;
            if t_shot < 8.0
                cmd.p_set = 3.0; cmd.pump_ff = 0.32;
            elseif t_shot < 13.0
                cmd.p_set = 9.0; cmd.pump_ff = 0.85;
            else
                frac = (t_shot - 13.0) / (spec.active_s - 13.0);
                cmd.p_set = 9.0 - 5.0 * frac;
                cmd.pump_ff = 0.78 - 0.38 * frac;
            end
        case 'turbo'
            cmd.p_set = 6.0; cmd.pump_ff = 0.75; cmd.solenoid = true;
        case 'dreamsteam'
            cmd.t_set = 147.0;
            cmd.steam_open = (t_shot >= 35.0);
            cmd.dreamsteam = cmd.steam_open;
    end
end

function [fire, acc] = bresenham_step(acc, duty)
    d = min(max(duty, 0.0), 1.0);
    if d <= 0.0
        acc = 0.0; fire = false; return;
    end
    if d >= 1.0
        acc = 0.0; fire = true; return;
    end
    acc = acc + d;
    if acc >= 1.0
        acc = acc - 1.0; fire = true;
    else
        fire = false;
    end
end

function q = ulka_flow(p, pressure_bar, duty)
    d = min(max(duty, 0.0), 1.0);
    if d <= 0.0
        q = 0.0; return;
    end
    pc = min(max(pressure_bar, 0.0), p.ulka_p_stall);
    norm = 1.0 - pc / p.ulka_p_stall;
    if norm <= 0.0
        q = 0.0; return;
    end
    q = d * p.ulka_q_free * (norm ^ p.ulka_exp);
end

function p_sat = sat_steam_bar(t_c)
    if t_c <= 0.0
        p_sat = 0.0061; return;
    end
    p_sat = exp(11.78 - 3885.7 / (t_c + 230.17));
end

function s = simulate_e24_profile(name, ff_enabled)
    p = e24_plant_params();
    spec = profile_spec(name);
    p.puck_r = spec.puck_r;

    dt = 1.0 / p.mains_freq_hz;
    n_steps = round((spec.preheat_s + spec.active_s + spec.post_s) * p.mains_freq_hz);

    t_b = spec.t_brew;
    t_g = (p.g_boiler_group * t_b + p.g_group_amb * p.t_amb_c) / (p.g_boiler_group + p.g_group_amb);
    t_rtd = t_b;
    h_w = max(0.0, p.g_boiler_amb * (t_b - p.t_amb_c) + p.g_boiler_group * (t_b - t_g));
    m_w_nom = p.boiler_volume_ml * p.water_rho_kg_per_ml;
    m_w = m_w_nom;
    p_bar = 0.0;
    fill_ml = 0.0;
    yield_ml = 0.0;

    kp = 0.75; ki = 0.12; kd = 0.85; d_alpha = 0.15; ff_gain = 1.12;
    pid_int = min(max(h_w / p.heater_max_w, -0.25), 0.45);
    prev_rtd = t_rtd;
    d_filt = 0.0;
    h_acc = 0.0;
    h_fired = 0;

    p_int = 0.0;
    p_acc = 0.0;
    ds_acc = 0.0;
    last_puck_q = 0.0;

    ss_err = 0.0;
    shot_t_min = 999.0;
    shot_t_max = -999.0;
    peak_p = 0.0;
    peak_t = 0.0;
    steam_end_t = spec.t_brew;
    min_w_frac = 1.0;

    for idx = 0:(n_steps - 1)
        t_tot = idx * dt;
        t_shot = t_tot - spec.preheat_s;
        cmd = profile_command(name, spec, t_shot);

        w_frac = m_w / m_w_nom;
        if cmd.dreamsteam
            if ~cmd.steam_open
                ds_acc = 0.0; pump_on = false;
            elseif t_b < 132.0 || w_frac >= 0.92
                [pump_on, ds_acc] = bresenham_step(ds_acc, 0.0);
            else
                ds_duty = 0.035;
                if w_frac < 0.72
                    ds_duty = ds_duty * 1.6;
                end
                [pump_on, ds_acc] = bresenham_step(ds_acc, ds_duty);
            end
        else
            if cmd.p_set <= 0.0
                p_int = 0.0;
                [pump_on, p_acc] = bresenham_step(p_acc, 0.0);
            else
                p_err = cmd.p_set - p_bar;
                tent_p = cmd.pump_ff + 0.22 * p_err + p_int;
                if ~(tent_p >= 1.0 && p_err > 0.0) && ~(tent_p <= 0.0 && p_err < 0.0)
                    p_int = min(max(p_int + 0.45 * p_err * dt, -0.35), 0.85);
                end
                p_duty = min(max(cmd.pump_ff + 0.22 * p_err + p_int, 0.0), 1.0);
                [pump_on, p_acc] = bresenham_step(p_acc, p_duty);
            end
        end

        est_flow = 0.0;
        if cmd.solenoid
            est_flow = last_puck_q;
        end
        err = cmd.t_set - t_rtd;
        raw_d = (t_rtd - prev_rtd) / dt;
        prev_rtd = t_rtd;
        d_filt = d_alpha * raw_d + (1.0 - d_alpha) * d_filt;

        ff_duty = 0.0;
        if ff_enabled && est_flow > 0.0
            ff_w = ff_gain * est_flow * p.water_rho_kg_per_ml * p.water_cp * max(0.0, cmd.t_set - p.t_inlet_c);
            ff_duty = ff_w / p.heater_max_w;
        end
        tent_h = kp * err + pid_int - kd * d_filt + ff_duty;
        if ~(tent_h >= 1.0 && err > 0.0) && ~(tent_h <= 0.0 && err < 0.0)
            pid_int = min(max(pid_int + ki * err * dt, -0.25), 0.45);
        end
        h_duty = min(max(kp * err + pid_int - kd * d_filt + ff_duty, 0.0), 1.0);
        [heater_on, h_acc] = bresenham_step(h_acc, h_duty);
        if heater_on
            h_fired = h_fired + 1;
        end

        sub = 4;
        h_sub = dt / sub;
        sum_puck = 0.0;
        sum_bin = 0.0;
        pd = double(pump_on);
        for k = 1:sub
            qp = ulka_flow(p, p_bar, pd);
            q_opv = 0.0;
            if p_bar > p.opv_crack_bar
                q_opv = p.opv_conductance * (p_bar - p.opv_crack_bar);
            end
            q_puck = 0.0;
            q_vent = 0.0;
            if cmd.solenoid
                if p_bar > 0.0
                    if fill_ml < p.headspace_ml
                        r_eff = p.headspace_r;
                    else
                        en = min(max(yield_ml / p.puck_erosion_vol, 0.0), 1.0);
                        r_eff = max(0.05, p.puck_r * (1.0 - p.puck_erosion_frac * en));
                    end
                    q_puck = sqrt(p_bar / r_eff);
                end
                q_net = qp - q_opv - q_puck;
            else
                if p_bar > 0.0
                    q_vent = p.vent_coeff * sqrt(p_bar);
                end
                q_net = -q_vent;
            end
            p_bar = min(max(p_bar + (q_net / p.c_hyd) * h_sub, 0.0), p.ulka_p_stall);
            if cmd.solenoid && q_puck > 0.0
                dv = q_puck * h_sub;
                if fill_ml < p.headspace_ml
                    rem = p.headspace_ml - fill_ml;
                    if dv <= rem
                        fill_ml = fill_ml + dv;
                    else
                        fill_ml = p.headspace_ml;
                        yield_ml = yield_ml + (dv - rem);
                    end
                else
                    yield_ml = yield_ml + dv;
                end
            end
            if cmd.solenoid
                q_bin = q_puck;
            elseif cmd.steam_open && pump_on
                q_bin = ulka_flow(p, sat_steam_bar(t_b), 1.0);
            else
                q_bin = 0.0;
            end
            sum_puck = sum_puck + q_puck;
            sum_bin = sum_bin + q_bin;
        end
        avg_puck = sum_puck / sub;
        avg_bin = sum_bin / sub;
        last_puck_q = avg_puck;

        h_cmd_w = double(heater_on) * p.heater_max_w;
        h_w = h_w + (dt / (p.heater_tau_s + dt)) * (h_cmd_w - h_w);

        steam_mdot = 0.0;
        if cmd.steam_open && t_b > 100.0 && m_w > 0.01
            ps = sat_steam_bar(t_b);
            if ps > p.p_atm_bar
                steam_mdot = p.steam_valve_coeff * sqrt(ps - p.p_atm_bar);
            end
        end
        p_steam = steam_mdot * p.water_h_fg;
        if ~cmd.solenoid
            m_w = min(max(m_w + avg_bin * p.water_rho_kg_per_ml * dt - steam_mdot * dt, 0.005), m_w_nom);
        end

        p_in = avg_bin * p.water_rho_kg_per_ml * p.water_cp * max(0.0, t_b - p.t_inlet_c);
        q_bg = p.g_boiler_group * (t_b - t_g);
        q_ba = p.g_boiler_amb * (t_b - p.t_amb_c);
        q_ga = p.g_group_amb * (t_g - p.t_amb_c);
        c_b = m_w * p.water_cp + p.brass_boiler_mass_kg * p.brass_cp;
        t_b = t_b + ((h_w - p_in - p_steam - q_bg - q_ba) / c_b) * dt;
        t_g = t_g + ((q_bg - q_ga) / p.grouphead_cap_j_k) * dt;
        t_rtd = t_rtd + (dt / (p.rtd_tau_s + dt)) * (t_b - t_rtd);

        if t_shot < 0.0 && t_tot >= spec.preheat_s * 0.5
            ss_err = max(ss_err, abs(t_b - spec.t_brew));
        end
        if t_shot >= 0.0 && t_shot < spec.active_s
            shot_t_min = min(shot_t_min, t_b);
            shot_t_max = max(shot_t_max, t_b);
            peak_p = max(peak_p, p_bar);
            if cmd.steam_open
                steam_end_t = t_b;
            end
        end
        peak_t = max(peak_t, t_b);
        min_w_frac = min(min_w_frac, m_w / m_w_nom);
    end

    s.steady_state_error_max_c = ss_err;
    s.shot_temp_min_c = shot_t_min;
    s.shot_temp_max_c = shot_t_max;
    s.shot_droop_c = max(0.0, spec.t_brew - shot_t_min);
    s.peak_pressure_bar = peak_p;
    s.final_vent_pressure_bar = p_bar;
    s.total_yield_ml = yield_ml;
    s.peak_temp_c = peak_t;
    s.steam_end_temp_c = steam_end_t;
    s.min_water_fraction = min_w_frac;
    s.heater_avg_duty = h_fired / n_steps;
end

function build_e24_simulink_model(model_name)
    % Programmatically constructs the E24 Simulink block diagram (.slx).
    if nargin < 1
        model_name = 'gaggia_e24_sin035r_plant';
    end
    if bdIsLoaded(model_name)
        close_system(model_name, 0);
    end
    new_system(model_name);
    add_block('simulink/Sources/Constant', [model_name '/T_set_C'], 'Value', '93.0', 'Position', [40 60 90 90]);
    add_block('simulink/Sources/Constant', [model_name '/P_set_bar'], 'Value', '9.0', 'Position', [40 160 90 190]);
    add_block('simulink/Continuous/Transfer Fcn', [model_name '/Heater_Lag'], ...
        'Numerator', '[1350]', 'Denominator', '[1.1 1]', 'Position', [220 55 310 95]);
    add_block('simulink/Continuous/Transfer Fcn', [model_name '/RTD_Lag'], ...
        'Numerator', '[1]', 'Denominator', '[1.4 1]', 'Position', [520 55 610 95]);
    add_block('simulink/Continuous/Integrator', [model_name '/Boiler_T_C'], ...
        'InitialCondition', '93.0', 'Position', [400 60 440 90]);
    add_block('simulink/Continuous/Integrator', [model_name '/Hydraulic_P_bar'], ...
        'InitialCondition', '0.0', 'LowerSaturationLimit', '0.0', ...
        'UpperSaturationLimit', '15.0', 'LimitOutput', 'on', 'Position', [400 160 440 190]);
    add_line(model_name, 'Boiler_T_C/1', 'RTD_Lag/1');
    save_system(model_name);
end
