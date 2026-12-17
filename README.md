# Trouve ton crush — Guide de démarrage rapide (Supabase)

L'application est maintenant connectée à **Supabase** pour gérer de vrais utilisateurs :
- Inscription et connexion par email + mot de passe
- Upload de vraies photos de profil (Supabase Storage)
- Publication / masquage du profil en un clic
- Découverte de vrais profils, likes, super likes et matchs mutuels
- Messagerie instantanée en temps réel (Supabase Realtime)

## Installation en 3 étapes simples

### 1. Créer la base de données sur Supabase
1. Crée un projet gratuit sur [supabase.com](https://supabase.com).
2. Ouvre **SQL Editor** > **New query**.
3. Copie tout le contenu de `supabase-schema.sql` et clique sur **Run**.
4. *(Recommandé pour tester vite)* : dans **Authentication > Sign In / Providers > Email**, tu peux désactiver **Confirm email** afin que les utilisateurs soient connectés immédiatement après l'inscription.

### 2. Ajouter tes clés Supabase
Ouvre `config.js` et remplace `SUPABASE_URL` et `SUPABASE_ANON_KEY` par ceux de ton projet (**Project Settings > API**).
*(Tu peux aussi entrer ces deux clés directement dans l'écran de configuration affiché au premier lancement de l'application.)*

### 3. Lancer l'application
Ouvre le dossier avec un petit serveur local, par exemple :
```bash
npx serve .
```
ou avec l'extension **Live Server** de VS Code, ou déploie directement le dossier sur **Vercel**, **Netlify** ou **GitHub Pages**.
