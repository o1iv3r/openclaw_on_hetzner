---
name: song
description: "Write and generate a full song with vocals (mp3) with music_generate: settle the style first, write the lyrics, then generate."
---

# Song

Use when the user asks for a song, a track, a jingle or any other music.

## 1. Settle what the song should be

Before generating, you need:

- what it is about, or the occasion and who it is for
- genre or style (a reference artist is fine)
- mood and tempo
- language of the lyrics
- voice (female, male, duet, choir), or instrumental

If something is missing and cannot be inferred from the request, ask for all of it in one short message, then wait. Do not call `music_generate` before the answer. If the user says "surprise me" or "you choose", decide yourself.

## 2. Write the title and lyrics

Give the song a short title, in the language of the lyrics. Write the lyrics yourself, in the requested language, for about two to three minutes of music: two or three verses, a chorus that repeats, optionally a bridge. Mark the sections: `[Verse 1]`, `[Chorus]`, `[Verse 2]`, `[Bridge]`, `[Outro]`. For an instrumental, only the title.

## 3. Generate

The model takes everything in one text, the `prompt`, up to 5000 characters. Call `music_generate` once with:

- `prompt`: first one or two sentences on genre, mood, tempo, instruments, voice, language and length ("about two and a half minutes"), then the lyrics from step 2 with their section markers. For an instrumental, say "instrumental, no vocals" instead of lyrics.
- `filename`: the title from step 2 with `.mp3`, e.g. `"Ada the Cat.mp3"`. It becomes the file's name in the chat; without it the file is called `output.mp3`.

Do not pass `lyrics`, `instrumental`, `durationSeconds`, `format` or `model`: the model ignores the first four, and the configuration chooses the model. The tool returns at once and the song arrives in the chat a few minutes later as an mp3, so tell the user it is on its way. Do not call it again while a song is in progress.

## Cost and failures

Each song costs about USD 0.10 from a separate prepaid music balance. Generate one song per request; offer a new version instead of making several. If generation fails with a balance, credit, payment or locked-account error, tell the user the music balance is used up and do not retry. On any other error, retry once at most.
