# Attend support desk

This fork of Zammad is the support desk of [Attend](https://attend.hackclub.com), Hack Club's event platform.
It adds:

- **Slack**: a post in the help channel or a direct message to the bot opens a ticket. Replies go both ways.
- **Attend**: a tab next to each ticket with the participants, guardians and organizers it is about.
- **Source**: every ticket says where it came from: a mailbox, a Slack channel or a Slack DM.

Email uses the Google channel that Zammad already has.

## Running it

`bin/docker-all-in-one` runs every process of Zammad in one container on port 8080, so one deployment is enough.
Only run one container at a time, two schedulers would do the same work twice.

Build the image from `Dockerfile` with the target `app`, and start it with `bin/docker-all-in-one`.

| Variable | Value |
| --- | --- |
| `POSTGRESQL_HOST`, `POSTGRESQL_PORT`, `POSTGRESQL_DB`, `POSTGRESQL_USER`, `POSTGRESQL_PASS` | The database |
| `POSTGRESQL_DB_CREATE` | `false` if the database already exists |
| `REDIS_URL` | `redis://…` |
| `ELASTICSEARCH_ENABLED` | `false`, search then uses the database |
| `ZAMMAD_FQDN`, `ZAMMAD_HTTP_TYPE` | The public host name, and `https`. Read on the first start only |
| `NGINX_SERVER_SCHEME` | `https` when TLS ends at the proxy in front |
| `RAILS_TRUSTED_PROXIES` | The addresses of the proxies in front, so that Zammad sees the real address of visitors |

Attachments are stored in the database, there is no volume to mount.

Whoever opens a new installation first becomes its administrator. Do that before others know the address.

## Slack

1. In Zammad, open _Channels → Slack_ and add the bot with its bot token, signing secret and channels. The optional
   user token lets the bot remove messages of helpers, such as macros.
2. Zammad then shows a **Request URL**. In the Slack app, use it for _Event Subscriptions_ and for
   _Interactivity & Shortcuts_. Remove the old options load URL.
3. Subscribe the bot to `message.channels`, `message.groups` and `message.im`. Nothing else is needed.
4. Under _App Home_, turn on the messages tab and allow people to write in it.
5. Bot scopes: `channels:history`, `channels:read`, `chat:write`, `chat:write.customize`, `files:read`, `files:write`,
   `groups:history`, `groups:read`, `im:history`, `im:write`, `reactions:write`, `users:read`, `users:read.email`.
   User scope: `chat:write`. Install the app again after changing scopes.
6. Invite the bot to the help channel, the tickets channel and the team channel.

A Slack app has one Request URL. An older bot on the same app stops getting messages as soon as it changes.

Good to know:

- Direct messages stay private: the tickets channel only gets a link to them.
- Somebody's direct messages join their open ticket. _Ask about something else_ starts another one.
- Internal notes never go to Slack. Replies do, with the name and photo of the agent.
- Members of the team channel can use `?resolve`, `?reopen`, `?faq` and `?stale` in a thread.
  That gives them no access to Zammad.
- A linked GitHub issue resolves its ticket when it is closed.

## Attend

1. Create an API token in Attend with the scopes `support:read` and `support:people`.
2. In Zammad, open _System → Integrations → Attend_, enter it and turn the integration on.
   The token is only ever sent to the endpoint it was saved with, so another endpoint needs its own token.

Zammad asks Attend when an agent opens the tab, and stores none of the answer. Attend logs whose details were shown.
Health and safeguarding details are never shown, only whether there are any, with a link to Attend.

## Email

1. Create a Google Cloud OAuth client of the type _Web application_. Zammad shows the redirect URL to enter under
   _Channels → Google → Connect Google App_.
2. Enter the client ID and secret there, then _Add Account_ and sign in with the mailbox.
3. Choose to keep messages on the server while another tool still reads the mailbox.
4. Look at _Manage → Trigger_ first: a new ticket sends an automatic reply by default.

## Sign in with Hack Club

1. Create an app in Hack Club Auth with the redirect URL `https://<host>/auth/openid_connect/callback` and the scopes
   `openid`, `email` and `profile`.
2. In Zammad, open _Settings → Security → Third-party Applications → OpenID Connect_ and enter the client ID, the
   secret and the issuer `https://auth.hackclub.com`.

People who sign in this way are customers until an administrator makes them agents.

## AI titles

Under _AI → Providers_, add a provider. Then add an agent of the type _Ticket Title Rewriter_ under _AI → AI Agents_, and
a trigger under _Manage → Trigger_ that runs it when a ticket is created.
