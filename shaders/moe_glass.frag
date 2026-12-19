#include <flutter/runtime_effect.glsl>

// Impeller supplies the backdrop texture and its size in physical pixels.
uniform vec2 uSize;
uniform float uRadius;
uniform float uDensity;
uniform float uLight;
uniform vec2 uContact;
uniform float uPressure;
uniform sampler2D uBackdrop;
out vec4 fragColor;

void main() {
    vec2 p = FlutterFragCoord().xy;
    vec2 halfSize = uSize * 0.5;
    float r = min(uRadius, min(halfSize.x, halfSize.y));
    vec2 center = p - halfSize;
    vec2 arc = max(abs(center) - halfSize + r, vec2(0.0));
    float span = length(arc);
    float inset = max(0.0, r - span);
    vec2 normal = sign(center) * arc / max(span, 0.001);
    float band = max(1.0, min(r * 0.82, uDensity * 11.0));
    float t = clamp(inset / band, 0.0, 1.0);
    // Two opposing bends taper to a flat, frosted central reading area.
    float bend = (1.0 - t) * (1.0 - t) * (0.86 - 2.5 * t);
    vec2 off = p - clamp(uContact, vec2(0.0), uSize);
    float contact = uPressure * (1.0 - smoothstep(0.0, 64.0 * uDensity, length(off)));
    vec2 uv = clamp((p - off * contact * 0.12 - normal * bend * band) / uSize, vec2(0.0), vec2(1.0));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    vec4 sampleColor = texture(uBackdrop, uv);
    float facing = abs(dot(normal, vec2(-0.56, -0.8285)));
    float rim = 1.0 - smoothstep(0.0, uDensity * 1.4, inset);
    float glint = min(1.0, rim * (0.12 + uLight * facing * facing) + contact * (0.18 + rim * 0.24));
    fragColor = vec4(mix(sampleColor.rgb, vec3(sampleColor.a), glint), sampleColor.a);
}
