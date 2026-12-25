# Pretend system

A small stand-in for a connected system, for testing on your own network only. It keeps everything in memory and says so when it starts.

```sh
node pretend-system/system.mjs
node pretend-system/system.mjs --lan   # listen on the local network
```

It listens on `127.0.0.1:8787` by default. Open `http://127.0.0.1:8787/` for the plain page where you approve an iPad and answer rings.

It speaks plain HTTP. The iPad app needs HTTPS for a system, so real iPad tests need a tunnel or a local certificate.
