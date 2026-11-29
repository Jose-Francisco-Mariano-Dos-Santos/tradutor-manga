#!/bin/sh
# Lista de módulos do OpenCV para o build do opencv_core (Android).
# O gerador oficial (dartcv4:gen_cmake_vars) procura o pubspec no lugar
# errado nesta versão e liga todos os módulos; este script o substitui.
# O app usa só: core, imgproc (resize/cvtColor), imgcodecs (JPEG/PNG/WebP), photo (inpaint).
cat <<'FIM'
###DARTCV_GEN_CMAKE_VAR_BEGIN###
CALIB3D=OFF
CONTRIB=OFF
DNN=OFF
FEATURES2D=OFF
FLANN=OFF
FREETYPE=OFF
HIGHGUI=OFF
IMGPROC=ON
IMGCODECS=ON
OBJDETECT=OFF
PHOTO=ON
STITCHING=OFF
VIDEO=OFF
VIDEOIO=OFF
###DARTCV_GEN_CMAKE_VAR_END###
FIM
