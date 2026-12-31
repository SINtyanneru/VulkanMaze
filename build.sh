mkdir -p build/

glslangValidator -V shader/triangle.vert -o build/triangle.vert.spv
glslangValidator -V shader/triangle.frag -o build/triangle.frag.spv
clang -lX11 -lvulkan src/main.m -o build/vulkanmaze