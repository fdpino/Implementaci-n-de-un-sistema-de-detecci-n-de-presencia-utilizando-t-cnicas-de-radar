%% ========== CONFIGURACIÓN DE LA USRP TRANSMISORA ==========
% IMPORTANTE: Cambiar según tu USRP
USRP_TX_SERIAL = '30C8169';  % Número de serie de tu USRP TX (ej: '30C8169' o '31CF8D2')
% Para encontrarlo ejecuta: findsdru

%% ========== PARÁMETROS DEL RADAR ==========
fc = 3.5e9;                    % Frecuencia central (3.5 GHz)
Fs = 10e6;                     % Frecuencia de muestreo (10 MHz)
Gain_tx = 25;                  % Ganancia del transmisor (ajustar 10-30 dB)

PRF = 1000;                    % Pulsos por segundo
PRI = 1/PRF;                   % Periodo entre pulsos (1 ms)
pulse_width = 10e-6;           % Duración del pulso (10 microsegundos)

% SELECCIONAR TIPO DE SEÑAL:
% 1 = Pulso Sinusoidal
% 2 = Pulso Chirp
% 3 = Pulso Wavelet
signal_type = 1;

% Si usas Wavelet (signal_type = 3), seleccionar:
wavelet_type = 'db4';          % Opciones: 'db4' o 'sym4' (NO 'haar')

%% ========== MENSAJES INICIALES ==========
fprintf('\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('          TRANSMISOR DE RADAR - USRP B210\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Buscando USRP con serial: %s\n', USRP_TX_SERIAL);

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

%% ========== GENERAR SEÑAL DE RADAR ==========
samples_per_pulse = round(pulse_width * Fs);
samples_per_PRI = round(PRI * Fs);
t_pulse = (0:samples_per_pulse-1)'/Fs;

fprintf('\nGenerando señal de radar...\n');

% Generar forma de onda según tipo seleccionado
switch signal_type
    case 1  % PULSO SINUSOIDAL
        f_pulse = 1e6;  % Frecuencia de modulación (1 MHz)
        pulse_signal = sin(2*pi*f_pulse*t_pulse);
        signal_name = 'Sinusoidal';
        fprintf('→ Tipo: Pulso Sinusoidal (%d kHz)\n', f_pulse/1e3);
        
    case 2  % PULSO CHIRP
        f0 = 0;         % Frecuencia inicial
        f1 = 5e6;       % Frecuencia final (5 MHz)
        pulse_signal = chirp(t_pulse, f0, pulse_width, f1, 'linear');
        signal_name = 'Chirp Lineal';
        fprintf('→ Tipo: Pulso Chirp (%d kHz → %d MHz)\n', f0/1e3, f1/1e6);
        
    case 3  % PULSO WAVELET
        [psi, ~] = wavefun(wavelet_type, 10);
        pulse_signal = interp1(linspace(0,1,length(psi)), psi, ...
                               linspace(0,1,samples_per_pulse), 'pchip');
        pulse_signal = pulse_signal(:);
        signal_name = ['Wavelet ' upper(wavelet_type)];
        fprintf('→ Tipo: Pulso Wavelet (%s)\n', wavelet_type);
        
    otherwise
        error('Tipo de señal no válido. Usar: 1, 2 o 3');
end

% Normalizar señal
pulse_signal = pulse_signal / max(abs(pulse_signal));

% Aplicar ventana Tukey para reducir lóbulos laterales
window = tukeywin(samples_per_pulse, 0.25);
pulse_signal = pulse_signal .* window;

% Crear tren de pulsos (un pulso por PRI)
tx_signal = zeros(samples_per_PRI, 1);
tx_signal(1:samples_per_pulse) = pulse_signal;

% Convertir a señal compleja (I/Q)
tx_signal = complex(tx_signal, zeros(size(tx_signal)));

fprintf('✓ Señal generada: %d muestras por pulso\n', samples_per_pulse);
fprintf('✓ Duty cycle: %.2f%%\n', (pulse_width * PRF * 100));

%% ========== CONFIGURAR TRANSMISOR USRP ==========
fprintf('\nConfigurando USRP B210 transmisora...\n');

try
    tx = comm.SDRuTransmitter(...
        'Platform', 'B210', ...
        'SerialNum', USRP_TX_SERIAL, ...
        'CenterFrequency', fc, ...
        'Gain', Gain_tx, ...
        'InterpolationFactor', 500, ...
        'MasterClockRate', Fs, ...
        'ChannelMapping', 1);  % Usar canal TX1
    
    fprintf('✓ USRP configurada correctamente\n');
catch ME
    error('Error al configurar USRP: %s', ME.message);
end

%% ========== VISUALIZACIÓN DE LA SEÑAL ==========
figure('Name', 'Señal Transmitida - Radar', 'Position', [100 100 1200 700]);

% Gráfica 1: Señal en el tiempo
subplot(3,1,1);
t_display = (0:length(tx_signal)-1)/Fs * 1e6;  % microsegundos
plot(t_display, real(tx_signal), 'b', 'LineWidth', 1.5);
grid on;
xlabel('Tiempo (μs)', 'FontSize', 11);
ylabel('Amplitud', 'FontSize', 11);
title(['Señal en el Tiempo - ' signal_name], 'FontSize', 13, 'FontWeight', 'bold');
xlim([0 pulse_width*1e6*2]);  % Mostrar primeros 2 pulsos

% Gráfica 2: Envolvente del pulso
subplot(3,1,2);
plot(t_display, abs(tx_signal), 'r', 'LineWidth', 2);
grid on;
xlabel('Tiempo (μs)', 'FontSize', 11);
ylabel('Amplitud', 'FontSize', 11);
title('Envolvente del Pulso', 'FontSize', 13, 'FontWeight', 'bold');
xlim([0 pulse_width*1e6*2]);

% Gráfica 3: Espectro de frecuencia
subplot(3,1,3);
[Pxx, F] = pwelch(tx_signal, hamming(512), 256, 1024, Fs, 'centered');
plot(F/1e6, 10*log10(Pxx), 'k', 'LineWidth', 1.5);
grid on;
xlabel('Frecuencia (MHz)', 'FontSize', 11);
ylabel('PSD (dB/Hz)', 'FontSize', 11);
title('Densidad Espectral de Potencia', 'FontSize', 13, 'FontWeight', 'bold');

%% ========== INICIAR TRANSMISIÓN ==========
fprintf('\n════════════════════════════════════════════════════════════════\n');
fprintf('                   TRANSMISIÓN INICIADA\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Frecuencia portadora:  %.3f GHz\n', fc/1e9);
fprintf('Tipo de señal:         %s\n', signal_name);
fprintf('PRF:                   %d Hz\n', PRF);
fprintf('Ancho de pulso:        %.1f μs\n', pulse_width*1e6);
fprintf('Ganancia TX:           %d dB\n', Gain_tx);
fprintf('Potencia por pulso:    Máxima disponible\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('\n⚠️  PRESIONE CTRL+C PARA DETENER LA TRANSMISIÓN ⚠️\n\n');

% Variables de control
num_pulses = 0;
start_time = tic;

try
    while true
        % Transmitir un PRI (periodo de repetición)
        tx(tx_signal);
        
        num_pulses = num_pulses + 1;
        
        % Mostrar estadísticas cada 500 pulsos
        if mod(num_pulses, 500) == 0
            elapsed = toc(start_time);
            fprintf('[%s] Pulsos: %6d | Tiempo: %6.1f s | Tasa: %.1f pulsos/s\n', ...
                    datestr(now, 'HH:MM:SS'), num_pulses, elapsed, num_pulses/elapsed);
        end
        
        % Pequeña pausa para mantener timing
        pause(PRI * 0.9);  % 90% del PRI
    end
    
catch ME
    if ~strcmp(ME.identifier, 'MATLAB:interrupt')
        fprintf('\n⚠️  ERROR: %s\n', ME.message);
    end
end

%% ========== FINALIZACIÓN ==========
fprintf('\n════════════════════════════════════════════════════════════════\n');
fprintf('                  TRANSMISIÓN DETENIDA\n');
fprintf('════════════════════════════════════════════════════════════════\n');
fprintf('Total de pulsos transmitidos: %d\n', num_pulses);
fprintf('Tiempo total de operación:    %.2f segundos\n', toc(start_time));
fprintf('════════════════════════════════════════════════════════════════\n');

% Liberar recursos
release(tx);
fprintf('\n✓ Recursos liberados correctamente\n');
fprintf('✓ USRP desconectada de forma segura\n\n');