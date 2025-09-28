%% TX/RX de imagen BLANCO & NEGRO (binaria) usando tu QPSK_modulation
% Requisitos: solo MATLAB base. NO usa toolboxes.
% Este script acepta cualquier formato de entrada (gris, indexado, RGBA),
% lo convierte a RGB HxWx3, luego a B/N (Otsu), modula en QPSK (tu mapeo),
% transmite por canal ideal/AWGN, demodula y reconstruye.

clear; clc; rng(1);

%% 1) Cargar imagen y convertir a B/N (binaria)
fname  = 'vlsi.jpeg';                % <-- cambia por el nombre real
imgRGB = load_rgb_any(fname);           % asegura HxWx3 uint8

% RGB -> GRIS (luma) sin toolbox
imgGray = uint8(0.2989*double(imgRGB(:,:,1)) + 0.5870*double(imgRGB(:,:,2)) + 0.1140*double(imgRGB(:,:,3)));

% GRIS -> BINARIO (elige método)
method = 'otsu';                        % 'otsu' (implementación propia) o 'fixed'
switch lower(method)
    case 'otsu'
        T = otsu_threshold(imgGray);    % umbral 0..255
    case 'fixed'
        T = 128;                        % umbral fijo
    otherwise
        error('Método no reconocido.');
end
imgBW = imgGray >= T;                   % lógico (1=blanco)

[H, W] = size(imgBW);

%% 2) BINARIO -> BITS (1 bit por píxel)
bits_tx = logical(imgBW(:));            % vector columna 0/1

% Asegurar longitud par (QPSK = 2 bits/símbolo)
padded = false;
if mod(numel(bits_tx),2) ~= 0
    bits_tx = [bits_tx; 0];             % agrega 1 bit de padding (0)
    padded = true;
end

%% 3) MODULACIÓN QPSK con TU función (I,Q en ±sqrt(2)/2)
[mod_I, mod_Q] = QPSK_modulation(uint8(bits_tx));   % tu mapeo 225/135/315/45
s = complex(mod_I, mod_Q).';                        % símbolos columna (Nx1)

%% 4) Canal (ideal o AWGN)
SNRdB = 15;                               % pon inf para canal ideal (sin errores)
if isfinite(SNRdB)
    Es = mean(abs(s).^2);                 % ~1
    N0 = Es/(10^(SNRdB/10));
    w  = sqrt(N0/2)*(randn(size(s)) + 1j*randn(size(s)));
else
    w = 0;
end
r = s + w;

%% 5) Demodulación acorde a tu mapeo angular
% Tu mapeo:
% 00 -> 225° (I-,Q-)
% 01 -> 135° (I-,Q+)
% 10 -> 315° (I+,Q-)
% 11 ->  45° (I+,Q+)
% Inverso por signos:
b1 = real(r) >= 0;    % bit 1 desde I
b2 = imag(r) >= 0;    % bit 2 desde Q
bits_rx = reshape([b1 b2].', [], 1);

% Recorta padding si se agregó
if padded
    bits_rx = bits_rx(1:end-1);
end
bits_rx = bits_rx(1:numel(imgBW));       % seguridad

%% 6) Reconstrucción y métrica
imgBW_rx = reshape(bits_rx, H, W);       % lógico
BER = mean(bits_rx ~= imgBW(:));         % tasa de error por píxel

fprintf('SNR=%.1f dB | BER (píxeles) = %.3e | Umbral T = %d\n', SNRdB, BER, round(T));

%% 7) Visualización
figure('Name','B/N por QPSK (tu modulador)');
subplot(1,3,1); image(imgRGB); axis image off; title('RGB original');
subplot(1,3,2); imagesc(imgBW);    colormap gray; axis image off; title(sprintf('B/N TX (T=%d)', round(T)));
subplot(1,3,3); imagesc(imgBW_rx); colormap gray; axis image off; title(sprintf('B/N RX (SNR=%.1f dB)', SNRdB));

figure('Name','Constelación RX'); plot(r, '.'); axis equal; grid on;
title(sprintf('Constelación recibida (SNR=%.1f dB)', SNRdB));
xlabel('I'); ylabel('Q');

%% =================== Funciones locales (sin toolbox) ===================

function T = otsu_threshold(Iu8)
% Umbral Otsu (0..255) implementado a mano para uint8
    I = uint8(Iu8);
    counts = histcounts(I, 0:256);      % histograma niveles 0..255
    p = counts / sum(counts);
    omega = cumsum(p);
    mu = cumsum((0:255).*p);
    mu_t = mu(end);
    sigma_b2 = (mu_t*omega - mu).^2 ./ (omega .* (1-omega) + eps);
    [~,k] = max(sigma_b2);
    T = k-1;                             % nivel 0..255
end

function [mod_I, mod_Q] = QPSK_modulation(bitStream)
% Tu modulador original, incrustado como función local.
% Entrada: bitStream (0/1), longitud par.
    mod_I = []; mod_Q = [];
    for i = 1:2:length(bitStream)
        if bitStream(i)==0 && bitStream(i+1)==0
            Ivalue = cosd(225); Qvalue = sind(225);
        elseif bitStream(i)==0 && bitStream(i+1)==1
            Ivalue = cosd(135); Qvalue = sind(135);
        elseif bitStream(i)==1 && bitStream(i+1)==0
            Ivalue = cosd(315); Qvalue = sind(315);
        else % 11
            Ivalue = cosd(45);  Qvalue = sind(45);
        end
        mod_I = [mod_I Ivalue]; %#ok<AGROW>
        mod_Q = [mod_Q Qvalue]; %#ok<AGROW>
    end
end

function imgRGB = load_rgb_any(fname)
% Lee cualquier imagen (grises, indexada, RGBA) y la convierte a RGB uint8 (HxWx3).
% Si trae alfa, compone sobre fondo blanco.
    [I, map, alpha] = imread(fname);  % map y alpha pueden venir vacíos

    % 1) Indexada (colormap) -> RGB
    if ~isempty(map)
        I = uint8( ind2rgb(I, map) * 255 );
    end

    % 2) Gris -> replicar a 3 canales
    if ndims(I)==2 || (ndims(I)==3 && size(I,3)==1)
        I = repmat(uint8(I), [1 1 3]);
    end

    % 3) RGBA o alpha separado -> compositing sobre blanco
    if ndims(I)==3 && size(I,3)==4
        RGB = I(:,:,1:3);
        A   = double(I(:,:,4))/255;         % [0,1], HxW
        A3  = repmat(A, [1 1 3]);           % HxWx3
        bg  = uint8(255*ones(size(RGB)));   % fondo blanco
        I   = uint8( A3 .* double(RGB) + (1-A3) .* double(bg) );
    elseif ~isempty(alpha)
        RGB = I(:,:,1:3);
        A   = double(alpha)/255;
        A3  = repmat(A, [1 1 3]);
        bg  = uint8(255*ones(size(RGB)));
        I   = uint8( A3 .* double(RGB) + (1-A3) .* double(bg) );
    end

    imgRGB = uint8(I(:,:,1:3));
end
