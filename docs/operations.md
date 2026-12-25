# Operations

## Backup

Everything lives in the volume `cookswifty-data`: the database, the images and (without `TOKEN_KEY`) the generated key.
Stop the container and copy the volume:

```bash
docker compose stop
docker run --rm -v cookswifty-data:/data -v "$PWD":/backup ubuntu tar czf /backup/cookswifty-backup.tgz -C /data .
docker compose start
```

Restore by extracting the archive into an empty volume of the same name.

## Logs and health

`docker compose logs -f cookswifty` shows the log (`-t` adds the time to each line); `LOG_LEVEL=debug` shows more.
The start line names the active log level. The daily cleanup logs a line even when there was nothing to remove. `GET /healthz` answers `ok`,
`GET /version` the running version.

[Back to the README](../README.md)
