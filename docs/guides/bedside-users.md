# Add bedside users

A signed-in user can acknowledge alarms on the bedside dashboard. The image has no default user, so add one first. You need SSH access to the device ([first boot setup](first-boot-setup.md)).

```bash
sudo medtech-bedside-user nurse-01
```

It asks for a PIN of 6 to 12 digits, stores a salted hash in `/var/lib/medtech/ui/users.json` and restarts the dashboard. Run it again to change the PIN. Use a code, never a name, because the code is sent with each acknowledgement.

The dashboard uses plain HTTP, so anyone who can watch the network can read a PIN. Use it only on a trusted network.
