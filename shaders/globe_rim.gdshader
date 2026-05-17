// Globe rim shader — appliqué sur un ColorRect plein écran (z_index = 10).
// - Transparent dans le cercle du globe (laisse voir les polygones en dessous)
// - Couleur océan en dehors du cercle (masque les polygones qui dépassent)
// - Rim light sur le bord du globe (effet sphère éclairée)
shader_type canvas_item;

uniform vec2  viewport_size   = vec2(1920.0, 1080.0);
uniform float globe_radius_px = 480.0;

// Couleur de fond / océan (en dehors du globe)
uniform vec4 ocean_color : source_color = vec4(0.178, 0.290, 0.290, 1.0);

// Couleur et largeur du rim light
uniform vec4  rim_color : source_color = vec4(0.75, 0.82, 0.82, 1.0);
uniform float rim_width_px = 18.0;   // largeur du halo en pixels

// Direction fictive de la lumière (normalisée dans l'espace UV [-1,1])
// Haut-gauche → bas-droit pour coller au style DataViz Dojo
uniform vec2 light_dir = vec2(-0.4, -0.6);


void fragment() {
	// Centre du globe en pixels (milieu de la fenêtre)
	vec2 center_px = viewport_size * 0.5;
	vec2 pixel     = UV * viewport_size;
	float dist     = length(pixel - center_px);

	float inner = globe_radius_px - rim_width_px;
	float outer = globe_radius_px;

	if (dist < inner) {
		// Intérieur du globe → transparent (on voit les polygones GlobeView)
		COLOR = vec4(0.0);

	} else if (dist < outer) {
		// Zone de rim light
		float t = (dist - inner) / (outer - inner);          // 0 = bord intérieur, 1 = bord extérieur

		// Direction du point par rapport au centre
		vec2 dir_norm = normalize(pixel - center_px);

		// Contribution lumineuse selon l'angle par rapport à la direction d'éclairage
		vec2 light_norm = normalize(light_dir);
		float light_dot = dot(dir_norm, light_norm) * 0.5 + 0.5;  // remappé [0,1]

		// Intensité du rim : fort sur le bord intérieur, s'estompe vers l'extérieur
		float rim_intensity = (1.0 - t) * (0.4 + 0.6 * (1.0 - light_dot));
		rim_intensity = clamp(rim_intensity, 0.0, 1.0);

		vec4 blended = mix(ocean_color, rim_color, rim_intensity * (1.0 - t));
		COLOR = blended;

	} else {
		// Extérieur : couleur océan plein (masque les polygones qui débordent)
		COLOR = ocean_color;
	}
}
