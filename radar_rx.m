%% ========== CONFIGURACIÓN DE LA USRP RECEPTORA ==========
% IMPORTANTE: Cambiar según tu USRP (debe ser diferente al TX)
USRP_RX_SERIAL = '31CF8D2';  % Número de serie de tu USRP RX
% Para encontrarlo ejecuta: findsdru

%% ========== PARÁMETROS DEL RADAR (DEBEN COINCIDIR CON TX) ==========
fc = 3.5e9;                    % Frecuencia central (3.5 GHz)
Fs = 10e6;                     % Frecuencia de muestreo (10 MHz)
Gain_rx = 35;                  % Ganancia del receptor (ajustar 20-40 dB)

PRF = 1000;                    % Pulsos por segundo (IGUAL que TX)
PRI = 1/PRF;                   % Periodo entre pulsos
pulse_width = 10e-6;           % Duración del pulso (IGUAL que TX)

% Velocidad de la luz
c = 3e8;  % m/s

% Parámetros de detección
max_range = 150;               % Rango máximo de detección (metros)
min_range = 1;                 % Rango mínimo (metros)
threshold_factor = 3.5;        % Factor de umbral sobre el ruido (ajustar 2-5)

% TIPO DE SEÑAL (DEBE COINCIDIR CON TX):
signal_type = 1;               % 1=Sinusoidal, 2=Chirp, 3=Wavelet
wavelet_type = 'db4';          % Si signal_type=3: 'db4' o 'sym4'

%% ========== MENSAJES INICIALES ==========
fprintf('\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('           RECEPTOR DE RADAR - USRP B210\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Buscando USRP con serial: %s\n', USRP_RX_SERIAL);

%% ========== VERIFICAR USRP ==========
try
    radios = findsdru;
    if isempty(radios)
        error('No se encontró ninguna USRP conectada. Verificar conexión USB.');
    end
    fprintf('✓ USRP encontrada\n');
catch
    error('Error al buscar USRP. Instalar: Communications Toolbox Support Package for USRP');
end

%% ========== GENERAR SEÑAL DE REFERENCIA (para correlación) ==========
fprintf('\nGenerando señal de referencia...\n');

samples_per_pulse = round(pulse_width * Fs);
samples_per_PRI = round(PRI * Fs);
t_pulse = (0:samples_per_pulse-1)'/Fs;

% Generar la MISMA señal que el transmisor
switch signal_type
    case 1  % PULSO SINUSOIDAL
        f_pulse = 1e6;
        ref_signal = sin(2*pi*f_pulse*t_pulse);
        signal_name = 'Sinusoidal';
        
    case 2  % PULSO CHIRP
        f0 = 0;
        f1 = 5e6;
        ref_signal = chirp(t_pulse, f0, pulse_width, f1, 'linear');
        signal_name = 'Chirp Lineal';
        
    case 3  % PULSO WAVELET
        [psi, ~] = wavefun(wavelet_type, 10);
        ref_signal = interp1(linspace(0,1,length(psi)), psi, ...
                             linspace(0,1,samples_per_pulse), 'pchip');
        ref_signal = ref_signal(:);
        signal_name = ['Wavelet ' upper(wavelet_type)];
end

% Normalizar y aplicar ventana (igual que TX)
ref_signal = ref_signal / max(abs(ref_signal));
window = tukeywin(samples_per_pulse, 0.25);
ref_signal = ref_signal .* window;

fprintf('✓ Señal de referencia generada: %s\n', signal_name);

%% ========== CONFIGURAR RECEPTOR USRP ==========
fprintf('\nConfigurando USRP B210 receptora...\n');

try
    rx = comm.SDRuReceiver(...
        'Platform', 'B210', ...
        'SerialNum', USRP_RX_SERIAL, ...
        'CenterFrequency', fc, ...
        'Gain', Gain_rx, ...
        'DecimationFactor', 500, ...
        'SamplesPerFrame', samples_per_PRI, ...
        'OutputDataType', 'double', ...
        'MasterClockRate', Fs, ...
        'ChannelMapping', 1);  % Usar canal RX1
    
    fprintf('✓ USRP configurada correctamente\n');
catch ME
    error('Error al configurar USRP: %s', ME.message);
end

%% ========== CONFIGURAR VISUALIZACIÓN ==========
fprintf('\nPreparando visualización...\n');

fig = figure('Name', 'Radar - Sistema de Detección de Objetos', ...
             'Position', [50 50 1400 900]);

% Subplot 1: Señal recibida en el tiempo
ax1 = subplot(3,2,1);
h_time = plot(ax1, 0, 0, 'b', 'LineWidth', 1);
grid(ax1, 'on');
xlabel(ax1, 'Tiempo (μs)');
ylabel(ax1, 'Amplitud');
title(ax1, 'Señal Recibida');
xlim(ax1, [0 PRI*1e6]);

% Subplot 2: Perfil de correlación
ax2 = subplot(3,2,2);
h_corr = plot(ax2, 0, 0, 'r', 'LineWidth', 2);
hold(ax2, 'on');
h_thresh = plot(ax2, [0 max_range], [0 0], 'k--', 'LineWidth', 2);
h_detect_marker = plot(ax2, 0, 0, 'go', 'MarkerSize', 12, 'MarkerFaceColor', 'g');
grid(ax2, 'on');
xlabel(ax2, 'Distancia (m)');
ylabel(ax2, 'Correlación');
title(ax2, 'Perfil de Correlación vs Distancia');
xlim(ax2, [min_range max_range]);
legend(ax2, 'Correlación', 'Umbral', 'Detección', 'Location', 'best');

% Subplot 3: Historial de detecciones
ax3 = subplot(3,2,[3,4]);
h_history = plot(ax3, 0, 0, 'go', 'MarkerSize', 8, 'MarkerFaceColor', 'g');
grid(ax3, 'on');
xlabel(ax3, 'Tiempo (s)');
ylabel(ax3, 'Distancia (m)');
title(ax3, 'Historial de Detecciones en el Tiempo');
ylim(ax3, [min_range max_range]);

% Subplot 4: Espectro de frecuencia
ax4 = subplot(3,2,5);
h_spec = plot(ax4, 0, 0, 'k', 'LineWidth', 1);
grid(ax4, 'on');
xlabel(ax4, 'Frecuencia (MHz)');
ylabel(ax4, 'Magnitud (dB)');
title(ax4, 'Espectro de la Señal Recibida');

% Subplot 5: Panel de información
ax5 = subplot(3,2,6);
axis(ax5, 'off');
h_info = text(ax5, 0.05, 0.95, '', ...
              'VerticalAlignment', 'top', ...
              'FontName', 'FixedWidth', ...
              'FontSize', 10);

fprintf('✓ Visualización configurada\n');

%% ========== VARIABLES DE ALMACENAMIENTO ==========
detection_times = [];
detection_ranges = [];
detection_strengths = [];
frame_count = 0;
detection_count = 0;

%% ========== INICIAR RECEPCIÓN ==========
fprintf('\n════════════════════════════════════════════════════════════════\n');
fprintf('                    RECEPCIÓN INICIADA\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Frecuencia portadora:  %.3f GHz\n', fc/1e9);
fprintf('Tipo de señal:         %s\n', signal_name);
fprintf('Rango de detección:    %.1f - %.1f m\n', min_range, max_range);
fprintf('Ganancia RX:           %d dB\n', Gain_rx);
fprintf('Factor de umbral:      %.1f\n', threshold_factor);
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('\n⚠️  PRESIONE CTRL+C PARA DETENER LA RECEPCIÓN ⚠️\n\n');

start_time = tic;

try
    while true
        % Recibir señal de la USRP
        [rx_signal, len] = rx();
        
        if len > 0
            frame_count = frame_count + 1;
            current_time = toc(start_time);
            
            %% PROCESAMIENTO DE SEÑAL
            
            % 1. Normalizar señal recibida
            rx_signal = rx_signal / (max(abs(rx_signal)) + eps);
            
            % 2. Correlación cruzada con señal de referencia
            [correlation, lags] = xcorr(rx_signal, ref_signal);
            correlation = abs(correlation);
            
            % 3. Convertir retardo a distancia
            delay_samples = lags(lags >= 0);
            correlation = correlation(lags >= 0);
            distances = (delay_samples / Fs) * c / 2;  % División por 2: ida y vuelta
            
            % 4. Filtrar por rango válido
            valid_idx = (distances >= min_range) & (distances <= max_range);
            distances = distances(valid_idx);
            correlation = correlation(valid_idx);
            
            % 5. Calcular umbral de detección
            noise_floor = mean(correlation(1:min(100, length(correlation))));
            noise_std = std(correlation(1:min(100, length(correlation))));
            threshold = noise_floor + threshold_factor * noise_std;
            
            % 6. Detección de picos (objetos)
            [peaks, locs] = findpeaks(correlation, ...
                                      'MinPeakHeight', threshold, ...
                                      'MinPeakDistance', round(1.0/c*Fs));  % Mín 1m separación
            
            detected_ranges = distances(locs);
            detected_strengths = peaks;
            
            % 7. Almacenar detecciones
            if ~isempty(detected_ranges)
                detection_times = [detection_times; repmat(current_time, length(detected_ranges), 1)];
                detection_ranges = [detection_ranges; detected_ranges];
                detection_strengths = [detection_strengths; detected_strengths];
                detection_count = detection_count + length(detected_ranges);
                
                % Mostrar en consola
                fprintf('[%6.1f s] Frame %5d: ', current_time, frame_count);
                for i = 1:length(detected_ranges)
                    fprintf('%.2f m (%.2f) | ', detected_ranges(i), detected_strengths(i)/threshold);
                end
                fprintf('\n');
            end
            
            % Mantener solo últimas 2000 detecciones
            if length(detection_times) > 2000
                detection_times = detection_times(end-1999:end);
                detection_ranges = detection_ranges(end-1999:end);
                detection_strengths = detection_strengths(end-1999:end);
            end
            
            %% ACTUALIZAR VISUALIZACIÓN (cada 3 frames)
            if mod(frame_count, 3) == 0
                % Señal recibida
                t_display = (0:length(rx_signal)-1)/Fs * 1e6;
                set(h_time, 'XData', t_display, 'YData', real(rx_signal));
                
                % Perfil de correlación
                set(h_corr, 'XData', distances, 'YData', correlation);
                set(h_thresh, 'YData', [threshold threshold]);
                
                % Marcadores de detección
                if ~isempty(detected_ranges)
                    set(h_detect_marker, 'XData', detected_ranges, 'YData', detected_strengths);
                else
                    set(h_detect_marker, 'XData', [], 'YData', []);
                end
                
                % Historial
                if ~isempty(detection_times)
                    set(h_history, 'XData', detection_times, 'YData', detection_ranges);
                    xlim(ax3, [max(0, current_time-20) current_time]);
                end
                
                % Espectro
                [Pxx, F] = pwelch(rx_signal, hamming(256), 128, 512, Fs, 'centered');
                set(h_spec, 'XData', F/1e6, 'YData', 10*log10(Pxx + eps));
                
                % Información
                if ~isempty(detected_ranges)
                    closest = min(detected_ranges);
                    farthest = max(detected_ranges);
                    avg_range = mean(detected_ranges);
                else
                    closest = 0;
                    farthest = 0;
                    avg_range = 0;
                end
                
                snr_estimate = 10*log10(max(correlation)/(noise_floor + eps));
                
                info_str = sprintf([...
                    '╔═══════════════════════════════╗\n' ...
                    '║   INFORMACIÓN DEL SISTEMA     ║\n' ...
                    '╠═══════════════════════════════╣\n' ...
                    '║ Frames:        %6d            ║\n' ...
                    '║ Tiempo:        %6.1f s        ║\n' ...
                    '║ Detecciones:   %6d            ║\n' ...
                    '║                               ║\n' ...
                    '║ ÚLTIMA MEDICIÓN               ║\n' ...
                    '║ Objetos:       %6d            ║\n' ...
                    '║ Más cercano:   %6.2f m        ║\n' ...
                    '║ Más lejano:    %6.2f m        ║\n' ...
                    '║ Promedio:      %6.2f m        ║\n' ...
                    '║                               ║\n' ...
                    '║ CALIDAD SEÑAL                 ║\n' ...
                    '║ Umbral:        %6.3f          ║\n' ...
                    '║ SNR estimado:  %6.1f dB       ║\n' ...
                    '╚═══════════════════════════════╝'], ...
                    frame_count, current_time, detection_count, ...
                    length(detected_ranges), closest, farthest, avg_range, ...
                    threshold, snr_estimate);
                
                set(h_info, 'String', info_str);
                
                drawnow limitrate;
            end
        end
    end
    
catch ME
    if ~strcmp(ME.identifier, 'MATLAB:interrupt')
        fprintf('\n⚠️  ERROR: %s\n', ME.message);
    end
end

%% ========== ANÁLISIS FINAL ==========
fprintf('\n════════════════════════════════════════════════════════════════\n');
fprintf('                   RECEPCIÓN DETENIDA\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Frames procesados:         %d\n', frame_count);
fprintf('Tiempo total:              %.2f s\n', toc(start_time));
fprintf('Total de detecciones:      %d\n', detection_count);

if ~isempty(detection_ranges)
    fprintf('\nESTADÍSTICAS DE DETECCIÓN:\n');
    fprintf('  Distancia mínima:        %.2f m\n', min(detection_ranges));
    fprintf('  Distancia máxima:        %.2f m\n', max(detection_ranges));
    fprintf('  Distancia promedio:      %.2f m\n', mean(detection_ranges));
    fprintf('  Desviación estándar:     %.2f m\n', std(detection_ranges));
    
    % Guardar resultados
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    filename = sprintf('radar_resultados_%s.mat', timestamp);
    
    radar_config.fc = fc;
    radar_config.PRF = PRF;
    radar_config.pulse_width = pulse_width;
    radar_config.signal_type = signal_name;
    radar_config.max_range = max_range;
    
    save(filename, 'detection_times', 'detection_ranges', 'detection_strengths', ...
         'radar_config', 'frame_count');
    
    fprintf('\n✓ Resultados guardados en: %s\n', filename);
else
    fprintf('\n⚠️  No se detectaron objetos durante la operación\n');
end

fprintf('════════════════════════════════════════════════════════════════\n');

%% LIBERAR RECURSOS
release(rx);
fprintf('\n✓ Recursos liberados correctamente\n');
fprintf('✓ USRP desconectada de forma segura\n\n');