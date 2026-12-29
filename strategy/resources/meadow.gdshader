shader_type canvas_item;
render_mode unshaded;

uniform vec2 map_pixels;
uniform sampler2D grain : repeat_enable, filter_linear;
varying vec2 point;

void vertex() {
    point = VERTEX;
}

// Four independent noise channels. The little lookup texture wraps, while
// each brush scale has a different direction and phase on the sheet.
vec4 noise_at(vec2 p) {
    return texture(grain, p / 128.0) - 0.5;
}

void fragment() {
    vec2 p = point * vec2(1.0, 1.6);
    vec2 side = max(-point, point - map_pixels);
    float edge = max(side.x, side.y);
    float pixel = max(0.65, fwidth(point.x));

    vec4 wash = noise_at(p / 304.0);
    vec4 drift = noise_at((p + wash.xy * 155.0) / 97.0);
    vec2 brush = p + drift.zw * 39.0;
    brush.x -= brush.y * 0.58;
    vec4 patch = noise_at(brush / vec2(49.0, 23.0));
    vec4 dabs = noise_at((brush + patch.zw * 8.0) / vec2(14.0, 5.4));
    vec4 flecks = noise_at(vec2(p.x + 0.42 * p.y, p.y) / vec2(1.7, 4.5));

    float light = 0.51 + 0.48 * wash.x + 0.26 * drift.y + 0.17 * patch.x + 0.10 * dabs.y;
    vec3 shade = vec3(0.20, 0.37, 0.24);
    vec3 sun = vec3(0.69, 0.74, 0.35);
    vec3 grass = mix(shade, sun, clamp(light, 0.0, 1.0));
    grass += vec3(0.073, 0.041, -0.022) * (wash.z + drift.x);
    grass += (0.055 * flecks.x + 0.063 * flecks.y * flecks.z) / max(pixel, 1.0);
    grass += 0.054 * smoothstep(0.23, 0.45, dabs.x + flecks.w * 0.26);
    grass *= 1.0 - smoothstep(-66.0, 0.0, edge) * 0.14;

    // Outside the playable edge the same grain fades into dark chart paper.
    if (edge > -3.0 * pixel) {
        float contour = 0.5 + 0.5 * cos((wash.x + 0.31 * drift.y) * 56.0);
        float hatch = cos((point.x - point.y) * 0.61);
        vec3 paper = vec3(0.067, 0.152, 0.137) + 0.025 * (wash.y + drift.z);
        paper += 0.025 * smoothstep(0.91, 1.0, contour) + 0.009 * hatch;
        paper += flecks.x * 0.014;
        grass = mix(grass, paper, smoothstep(-pixel, pixel, edge) * mix(0.56, 1.0, smoothstep(0.0, 134.0, edge)));
    }

    // Inlaid double rule with diamond marks. Tick spacing is decorative
    // and independent of the invisible movement grid.
    if (abs(edge) < 13.0) {
        float along = side.x > side.y ? point.y : point.x;
        float tick = abs(mod(along + 105.0, 210.0) - 105.0);
        float diamond = tick + abs(edge - 3.0);
        float aa = pixel * 0.65;
        float outer = abs(edge - 6.0);
        float line = min(abs(edge) - 0.98, outer - 0.5);
        float inset = min(line - 1.1, diamond - 8.0);
        vec3 gold = vec3(0.90, 0.78, 0.47);
        grass = mix(grass, vec3(0.10, 0.18, 0.13), 0.84 * (1.0 - smoothstep(-aa, aa, inset)));
        float crest = min(line, diamond - 6.0);
        grass = mix(grass, gold, 0.87 * (1.0 - smoothstep(-aa, aa, crest)));
        grass = mix(grass, vec3(0.19, 0.31, 0.24), 1.0 - smoothstep(1.8 - aa, 1.8 + aa, diamond));
    }
    COLOR = vec4(grass, 1.0);
}
