# Export vidéo de « La Pousse Magique de Noël »

Ces scripts transforment l'épisode interactif (page artifact) en MP4, image par image, sans toucher à l'histoire :
si personne ne touche l'écran, l'épisode continue tout seul, et c'est ce déroulé qui est filmé.

1. `build.py page.html site/index.html` : copie la page en local (GSAP et polices locales, pas de CDN),
   cache le pupitre et note chaque son joué (fichier, instant, vitesse, volume) au lieu de le jouer.
2. Servir `site/` (avec `assets/`, `audio/`, `gsap.min.js`, `Fredoka.ttf`, `Nunito.ttf`) sur le port 8765, puis
   `node rec.js h sortie_h` (1920x1080) ou `node rec.js v sortie_v --sh 580` (1080x1920 avec bandeaux titre).
   L'horloge de la page est virtuelle : 30 images par seconde exactes, quelle que soit la vitesse de la machine.
3. `python3 mix.py sortie/audio.json site/audio <nb_images> son.wav` : reconstruit la bande son
   (voix accélérées sans changer la hauteur, musique en boucle, bruitages, volumes), normalisée à -16 LUFS.
4. ffmpeg assemble images et son (libx264 crf 20, yuv420p, AAC 160k, faststart), fondu de fin 1,2 s.
