# LifeHub

A responsive, installable daily dashboard built with plain HTML, CSS and JavaScript.

## Features
- Task list with completion and deletion
- Daily habit checklist with automatic daily reset
- 25-minute focus timer and session counter
- Auto-saving notes
- Dark/light theme
- Local JSON backup export
- Offline app shell through a service worker
- Mobile-friendly layout and install manifest

## Run locally
Open `index.html` through a local static web server. Service workers and install prompts require HTTPS or localhost.

## Deploy
The GitHub Pages workflow publishes this folder at the repository Pages site under `/lifehub/`.

## Privacy
Your tasks, habits, notes, theme and focus count are stored in this browser's localStorage. They are not uploaded to a server. Export a JSON backup from the download icon.
