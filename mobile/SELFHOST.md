# Legacy self-host deployment status

The scripts and server in this directory are inherited GymMane components. They do not provide the hosted EatInformed API, account model, or food-scanning service, and are not a supported way to deploy EatInformed.

Do not run `selfhost/install.sh`, `selfhost/install.ps1`, or `compose.yaml` on a public server. The legacy server binds to loopback by default and rejects requests unless its password is configured. A reverse proxy, TLS, data migration, and deployment behavior have not been validated for EatInformed.

The sources and required notices remain available under the [GPL-3.0-only license](LICENSE), [additional terms](ADDITIONAL_TERMS.md), and [credits](CREDITS.md). The required attribution is **Based on GymMane by InlitX**.
