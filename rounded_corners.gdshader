shader_type canvas_item;

uniform float corner_radius : hint_range(0.0, 256.0) = 16.0;
uniform vec2 rect_size = vec2(450.0, 450.0); // Pass node size in pixels

// Signed Distance Field for a rounded rectangle
float sdf_rounded_rect(vec2 p, vec2 b, float r) {
    vec2 d = abs(p) - b + vec2(r);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r;
}

void fragment() {
    // Use the rect_size uniform passed from the script (or default)
    vec2 size = rect_size;
    
    // Position relative to the center of the control node
    vec2 p = (UV - 0.5) * size;
    
    // Half-dimensions of the control node
    vec2 b = size * 0.5;
    
    // Clamp the corner radius to prevent it from exceeding the half-dimensions of the rect
    float r = min(corner_radius, min(b.x, b.y));
    
    // Calculate the distance to the rounded rectangle edge
    float d = sdf_rounded_rect(p, b, r);
    
    // Get the texture color at the current UV
    vec4 tex = texture(TEXTURE, UV);
    
    // Apply smooth step for clean anti-aliased edge clipping
    float alpha = smoothstep(1.0, 0.0, d);
    COLOR = vec4(tex.rgb, tex.a * alpha);
}
