#version 300 es
// vec4 jfaStep2D(sampler2D seedTex, ivec2 pixel, ivec2 texSize, int jumpDist) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf2d/fn-121-jfaStep2D
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }

// ---- shader-skills library: hash ----
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: sdf2d ----
// One 2D Jump Flooding Algorithm (JFA) propagation step over a 3x3 neighborhood at offset jumpDist pixels. seedTex encodes (seedPixelX, seedPixelY, validFlag > 0.5, sign) using nearest-neighbor float storage. Preserves the pixel's own sign in .w while propagating the closest valid seed coordinate in .xy.
vec4 jfaStep2D(sampler2D seedTex, ivec2 pixel, ivec2 texSize, int jumpDist) {
    vec2 p = vec2(pixel) + 0.5;
    vec4 selfSample = texelFetch(seedTex, clamp(pixel, ivec2(0), texSize - 1), 0);
    vec2 bestSeed = selfSample.xy;
    float bestValid = selfSample.z;
    float bestDist2 = (bestValid > 0.5) ? dot2(p - bestSeed) : 1e20;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dy == 0) continue;
            ivec2 q = pixel + ivec2(dx, dy) * jumpDist;
            if (q.x < 0 || q.y < 0 || q.x >= texSize.x || q.y >= texSize.y) continue;
            vec4 cand = texelFetch(seedTex, q, 0);
            if (cand.z > 0.5) {
                float d2 = dot2(p - cand.xy);
                if (d2 < bestDist2) {
                    bestDist2 = d2;
                    bestSeed = cand.xy;
                    bestValid = 1.0;
                }
            }
        }
    }
    return vec4(bestSeed, bestValid, selfSample.w);
}

// ---- shader ----
// Native JFA host, Buffer A, RGBA32F nearest, 256 square, feedback on channel 0.
void mainImage(out vec4 color, in vec2 coord) {
    ivec2 p = ivec2(coord), size = ivec2(iResolution.xy);
    if(iFrame==0) {
        vec2 id = floor(coord/23.0);
        vec2 site = floor(23.0*(id+0.15+0.70*hash22(id)))+0.5;
        float side = coord.y < 128.0+24.0*sin(coord.x*0.05) ? -1.0 : 1.0;
        color = vec4(site,float(all(equal(coord,site))),side);
    } else if(iFrame<=7) {
        color = jfaStep2D(iChannel0,p,size,128>>(iFrame-1));
    } else {
        // Hold the four interleaved subgrids. Image performs the decisive unit jump.
        color = texelFetch(iChannel0,p,0);
    }
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); }
