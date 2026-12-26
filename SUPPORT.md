# PlugDrop Support

*[Versión en español](SOPORTE.md)*

Found a problem or have an idea? [Open an issue on GitHub](https://github.com/edfrutos/PlugDrop/issues/new). It is a public site: do not include passwords, private keys, or your server's details.

## Frequently asked questions

**What do I need?** A Mac with macOS 14 or later, and SSH access to your server with a private key.

**What languages is the app available in?** English and Spanish. It follows your Mac's language; to change only PlugDrop, go to *System Settings → General → Language & Region → Applications*.

**Which keys are supported?** Ed25519 and ECDSA in OpenSSH format, with or without a passphrase. RSA keys are not supported; you can create a new key in Terminal with `ssh-keygen -t ed25519` and add the `.pub` file to your server.

**I can't find my key.** It is usually in the hidden `.ssh` folder in your home folder. Choose the file without `.pub`.

**“The server rejected the username or key.”** Check the username, and that the public key is authorized on the server. After several failed attempts, some servers block connections for a while.

**“The Server’s Identity Has Changed.”** It may have been reinstalled, or someone may be impersonating it. Continue only if you know why.

**I asked for ZIP and got TAR.GZ.** Your server does not have `zip` installed. The contents are the same.

**Does it change anything on my server?** No. PlugDrop only reads.

[Privacy policy](PRIVACY.md)
