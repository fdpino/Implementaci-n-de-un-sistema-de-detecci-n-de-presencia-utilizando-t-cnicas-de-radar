% =========================================================================
% SISTEMA DE RADAR COMPLETO CON INTERFAZ GRÁFICA
% Control Integrado TX/RX para USRP B210
% =========================================================================

function radar_system_gui()
    %% CREAR INTERFAZ GRÁFICA
    fig = uifigure('Name', 'Sistema de Radar USRP B210', ...
                   'Position', [100 100 800 600]);
    
    % Panel de configuración
    config_panel = uipanel(fig, 'Title', 'Configuración del Radar', ...
                          'Position', [20 400 360 180]);
    
    % Frecuencia central
    uilabel(config_panel, 'Position', [10 140 100 22], 'Text', 'Frecuencia (GHz):');
    freq_field = uieditfield(config_panel, 'numeric', ...
                            'Position', [120 140 100 22], 'Value', 3.5, ...
                            'Limits', [2 6]);
    
    % PRF
    uilabel(config_panel, 'Position', [10 110 100 22], 'Text', 'PRF (Hz):');
    prf_field = uieditfield(config_panel, 'numeric', ...
                           'Position', [120 110 100 22], 'Value', 1000, ...
                           'Limits', [100 10000]);
    
    % Ancho de pulso
    uilabel(config_panel, 'Position', [10 80 100 22], 'Text', 'Ancho Pulso (μs):');
    pw_field = uieditfield(config_panel, 'numeric', ...
                          'Position', [120 80 100 22], 'Value', 10, ...
                          'Limits', [1 100]);
    
    % Tipo de señal
    uilabel(config_panel, 'Position', [10 50 100 22], 'Text', 'Tipo de Señal:');
    signal_dropdown = uidropdown(config_panel, ...
                                'Position', [120 50 150 22], ...
                                'Items', {'Sinusoidal', 'Chirp', 'Wavelet-db4', 'Wavelet-sym4'}, ...
                                'Value', 'Sinusoidal');
    
    % Rango máximo
    uilabel(config_panel, 'Position', [10 20 100 22], 'Text', 'Rango Máx (m):');
    range_field = uieditfield(config_panel, 'numeric', ...
                             'Position', [120 20 100 22], 'Value', 150, ...
                             'Limits', [10 500]);
    
    % Panel de control
    control_panel = uipanel(fig, 'Title', 'Control', ...
                           'Position', [400 400 380 180]);
    
    % Botones
    start_btn = uibutton(control_panel, 'push', ...
                        'Text', 'INICIAR RADAR', ...
                        'Position', [20 110 150 40], ...
                        'FontSize', 14, ...
                        'BackgroundColor', [0.2 0.8 0.2], ...
                        'ButtonPushedFcn', @(btn,event) startRadar());
    
    stop_btn = uibutton(control_panel, 'push', ...
                       'Text', 'DETENER', ...
                       'Position', [200 110 150 40], ...
                       'FontSize', 14, ...
                       'BackgroundColor', [0.8 0.2 0.2], ...
                       'Enable', 'off', ...
                       'ButtonPushedFcn', @(btn,event) stopRadar());
    
    save_btn = uibutton(control_panel, 'push', ...
                       'Text', 'Guardar Resultados', ...
                       'Position', [20 50 330 30], ...
                       'ButtonPushedFcn', @(btn,event) saveResults());
    
    % Estado
    status_label = uilabel(control_panel, ...
                          'Position', [20 10 330 30], ...
                          'Text', 'Estado: Detenido', ...
                          'FontSize', 12, ...
                          'FontWeight', 'bold', ...
                          'FontColor', [0.5 0.5 0.5]);
    
    % Área de visualización
    axes_panel = uipanel(fig, 'Title', 'Visualización', ...
                        'Position', [20 20 760 360]);
    
    ax1 = uiaxes(axes_panel, 'Position', [20 200 350 140]);
    title(ax1, 'Señal Recibida');
    xlabel(ax1, 'Tiempo (μs)');
    ylabel(ax1, 'Amplitud');
    grid(ax1, 'on');
    
    ax2 = uiaxes(axes_panel, 'Position', [390 200 350 140]);
    title(ax2, 'Perfil de Correlación');
    xlabel(ax2, 'Distancia (m)');
    ylabel(ax2, 'Correlación');
    grid(ax2, 'on');
    
    ax3 = uiaxes(axes_panel, 'Position', [20 20 720 160]);
    title(ax3, 'Detecciones en el Tiempo');
    xlabel(ax3, 'Tiempo (s)');
    ylabel(ax3, 'Distancia (m)');
    grid(ax3, 'on');
    
    % Variables globales
    running = false;
    tx_obj = [];
    rx_obj = [];
    detection_data = struct('times', [], 'ranges', []);
    
    %% FUNCIÓN PARA INICIAR EL RADAR
    function startRadar()
        try
            % Deshabilitar controles
            start_btn.Enable = 'off';
            stop_btn.Enable = 'on';
            status_label.Text = 'Estado: Inicializando...';
            status_label.FontColor = [1 0.5 0];
            drawnow;
            
            % Leer parámetros
            fc = freq_field.Value * 1e9;
            PRF = prf_field.Value;
            pulse_width = pw_field.Value * 1e-6;
            max_range = range_field.Value;
            signal_type = signal_dropdown.Value;
            
            Fs = 10e6;
            PRI = 1/PRF;
            samples_per_pulse = round(pulse_width * Fs);
            samples_per_PRI = round(PRI * Fs);
            
            % Generar señal de transmisión
            [tx_signal, ref_signal] = generateSignal(signal_type, samples_per_pulse, Fs);
            
            % Extender a PRI completo
            tx_waveform = zeros(samples_per_PRI, 1);
            tx_waveform(1:length(tx_signal)) = tx_signal;
            tx_waveform = complex(tx_waveform);
            
            % Configurar USRP TX
            % USRP Serial: 30ECB92 (modo full-duplex con UNA antena)
            % ChannelMapping: 1 = TX/RX port (puerto combinado)
            tx_obj = comm.SDRuTransmitter(...
                'Platform', 'B210', ...
                'SerialNum', '30ECB92', ...
                'CenterFrequency', fc, ...
                'Gain', 15, ...  % Ganancia TX reducida para evitar saturación
                'InterpolationFactor', 500, ...
                'ChannelMapping', 1, ...  % TX/RX port
                'MasterClockRate', Fs);
            
            % Configurar USRP RX
            % Mismo puerto TX/RX con una sola antena
            rx_obj = comm.SDRuReceiver(...
                'Platform', 'B210', ...
                'SerialNum', '30ECB92', ...
                'CenterFrequency', fc, ...
                'Gain', 25, ...  % Ganancia RX reducida para evitar saturación
                'DecimationFactor', 500, ...
                'SamplesPerFrame', samples_per_PRI, ...
                'OutputDataType', 'double', ...
                'ChannelMapping', 1, ...  % TX/RX port
                'MasterClockRate', Fs);
            
            status_label.Text = 'Estado: En funcionamiento';
            status_label.FontColor = [0 0.8 0];
            running = true;
            
            % Bucle principal
            frame_count = 0;
            start_time = tic;
            
            while running
                % Transmitir
                tx_obj(tx_waveform);
                
                % Recibir
                [rx_signal, len] = rx_obj();
                
                if len > 0
                    frame_count = frame_count + 1;
                    current_time = toc(start_time);
                    
                    % Procesar y visualizar
                    processAndDisplay(rx_signal, ref_signal, Fs, max_range, current_time);
                end
                
                % Actualizar cada 10 frames
                if mod(frame_count, 10) == 0
                    pause(0.01);
                    drawnow;
                end
            end
            
        catch ME
            uialert(fig, ME.message, 'Error');
            stopRadar();
        end
    end
    
    %% FUNCIÓN PARA DETENER EL RADAR
    function stopRadar()
        running = false;
        
        if ~isempty(tx_obj)
            release(tx_obj);
        end
        if ~isempty(rx_obj)
            release(rx_obj);
        end
        
        start_btn.Enable = 'on';
        stop_btn.Enable = 'off';
        status_label.Text = 'Estado: Detenido';
        status_label.FontColor = [0.5 0.5 0.5];
    end
    
    %% FUNCIÓN PARA GENERAR SEÑALES
    function [tx_sig, ref_sig] = generateSignal(type, N, Fs)
        t = (0:N-1)'/Fs;
        
        switch type
            case 'Sinusoidal'
                sig = sin(2*pi*1e6*t);
            case 'Chirp'
                sig = chirp(t, 0, t(end), 5e6, 'linear');
            case 'Wavelet-db4'
                [psi, ~] = wavefun('db4', 10);
                sig = interp1(linspace(0,1,length(psi)), psi, linspace(0,1,N), 'pchip')';
            case 'Wavelet-sym4'
                [psi, ~] = wavefun('sym4', 10);
                sig = interp1(linspace(0,1,length(psi)), psi, linspace(0,1,N), 'pchip')';
        end
        
        % Normalizar y ventana
        sig = sig / max(abs(sig));
        win = tukeywin(N, 0.25);
        tx_sig = sig .* win;
        ref_sig = tx_sig;
    end
    
    %% FUNCIÓN PARA PROCESAR Y VISUALIZAR
    function processAndDisplay(rx_sig, ref_sig, Fs, max_range, t_current)
        c = 3e8;
        
        % Normalizar
        rx_sig = rx_sig / (max(abs(rx_sig)) + eps);
        
        % Correlación
        [corr, lags] = xcorr(rx_sig, ref_sig);
        corr = abs(corr);
        
        % Convertir a distancia
        delay = lags(lags >= 0);
        corr = corr(lags >= 0);
        dist = (delay / Fs) * c / 2;
        
        valid = dist <= max_range;
        dist = dist(valid);
        corr = corr(valid);
        
        % Detección
        threshold = mean(corr(1:min(100, length(corr)))) * 3;
        [~, locs] = findpeaks(corr, 'MinPeakHeight', threshold);
        detected = dist(locs);
        
        % Almacenar
        if ~isempty(detected)
            detection_data.times = [detection_data.times; repmat(t_current, length(detected), 1)];
            detection_data.ranges = [detection_data.ranges; detected];
        end
        
        % Visualizar
        t_display = (0:length(rx_sig)-1)/Fs * 1e6;
        plot(ax1, t_display, real(rx_sig), 'b');
        
        plot(ax2, dist, corr, 'r', 'LineWidth', 1.5);
        hold(ax2, 'on');
        yline(ax2, threshold, 'k--', 'LineWidth', 2);
        hold(ax2, 'off');
        
        if ~isempty(detection_data.times)
            plot(ax3, detection_data.times, detection_data.ranges, 'go', 'MarkerSize', 8);
            xlim(ax3, [max(0, t_current-10) t_current]);
        end
    end
    
    %% FUNCIÓN PARA GUARDAR RESULTADOS
    function saveResults()
        if isempty(detection_data.times)
            uialert(fig, 'No hay datos para guardar', 'Aviso');
            return;
        end
        
        [file, path] = uiputfile('resultados_radar.mat', 'Guardar Resultados');
        if file ~= 0
            save(fullfile(path, file), 'detection_data');
            uialert(fig, 'Resultados guardados correctamente', 'Éxito');
        end
    end
end