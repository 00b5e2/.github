# What each surface can do

Made by `scripts/parity.py --write`. Do not edit it.

The rule: all of them can do the same. A **no** says why. What is **missing** has an issue, and nothing new can be missing: `ci-local.sh` fails, and no image is pushed.

The operations of admin.00b5e2.com are not here.

Not built yet: iPhone, Mac.

82 functions. Missing today: Console 2, CLI 0, MCP 0.

| Function | API | Console | CLI | MCP |
| --- | --- | --- | --- | --- |
| A one-time way into a private development or preview address, for a member's browser | `POST /v1/access-tickets` | `requestTicket` | no: the browser asks for it when a member opens a private address | no: lets a browser into a private address |
| Give an agent its own token after login (MCP clients) | `POST /v1/agent-tokens` | no: for MCP clients that log in alone | no: for MCP clients that log in alone; here it is `tokens create` | no: part of logging in to an MCP client; create_token makes the others |
| Actions that wait for a person, and what was decided | `GET /v1/approvals` | `approvals` | `approvals ls` | `list_approvals` |
| One approval; ask now and then until it is not pending | `GET /v1/approvals/{id}` | `approval` | `approvals get` | `get_approval` |
| Approve it, as a person in the web | `POST /v1/approvals/{id}/approve` | `approval.approve` | no: only a person decides, in the web | no: only a person in the console decides |
| Say no, as a person in the web | `POST /v1/approvals/{id}/deny` | `approval.deny` | no: only a person decides, in the web | no: only a person in the console decides |
| What each token and person did, refusals included | `GET /v1/audit` | `activity` | `audit` | `get_audit` |
| Status, build log and address of a deploy | `GET /v1/deploys/{id}` | `deploy` | `deploys get` | `get_deployment` |
| Move a development deploy to production, same image | `POST /v1/deploys/{id}/promote` | `deploy.promote` | `promote` | `promote` |
| Domains and their state | `GET /v1/domains` | `domains` | `domains ls` | `list_domains` |
| Remove a domain | `DELETE /v1/domains/{domain}` | `domain.delete` | `domains rm` | `remove_domain` |
| Check the records and issue HTTPS | `POST /v1/domains/{domain}/verify` | `domain.verify` | `domains verify` | `verify_domain` |
| GitHub accounts and repositories the organisation can deploy | `GET /v1/github` | `github` | `github ls` | `list_git_hub` |
| Finish connecting GitHub with the code and state it sent back; only the person who started it | `POST /v1/github/complete` | `github.complete` | no: the browser finishes what `github connect` begins | no: the browser comes back here from GitHub |
| Start connecting GitHub: where the person proves what they control | `POST /v1/github/connect` | `github.connect` | `github connect` | no: the person proves in a browser what they control |
| Stop deploying from a GitHub account | `DELETE /v1/github/{installation}` | `github.disconnect` | `github disconnect` | no: stops every project of the account, and only a browser connects it again |
| Open invites | `GET /v1/invites` | `invites` | `invites ls` | `list_invites` |
| Invite someone to the organisation or one project | `POST /v1/invites` | `invite.create` | `members invite` | `create_invite` |
| Accept an invite | `POST /v1/invites/accept` | `acceptInvite` | `invites accept` | no: only the person who was invited accepts |
| Cancel an invite | `DELETE /v1/invites/{id}` | `invite.revoke` | `invites rm` | `revoke_invite` |
| Send an invite again with a new link and 7 more days; the old link stops working | `POST /v1/invites/{id}/resend` | `invite.resend` | `invites resend` | `resend_invite` |
| Members and their roles | `GET /v1/members` | `members` | `members ls` | `list_members` |
| Remove a member and free the seat | `DELETE /v1/members/{email}` | `member.remove` | `members rm` | `remove_member` |
| Change the role or the projects of a member | `PATCH /v1/members/{email}` | `member.role` | `members role` | `update_member` |
| Allowed paths between projects | `GET /v1/network` | `network` | `network ls` | `list_network` |
| Let one project reach another of the organisation | `POST /v1/network` | `network.allow` | `network allow` | `allow_network` |
| Where each kind of notification goes | `GET /v1/notification-settings` | `notificationPrefs` | `notifications settings` | no: where a person gets their notifications is theirs |
| Choose where each kind goes | `PUT /v1/notification-settings` | `notifications.prefs` | `notifications settings` | no: where a person gets their notifications is theirs |
| Notifications in the console | `GET /v1/notifications` | `notifications` | `notifications ls` | `list_notifications` |
| Mark a notification, or all, as read | `POST /v1/notifications/{id}/read` | `notifications.read` | `notifications read` | no: what a person has read is theirs |
| The organisation: seats, cubes and settings | `GET /v1/org` | `org` | `org get` | `get_org` |
| Change organisation settings | `PATCH /v1/org` | `org.update` | `org set`, `sleep set` | `update_org` |
| Projects | `GET /v1/projects` | `projects` | `ls` | `list_projects` |
| Create a project, from a repo or empty | `POST /v1/projects` | `project.create` | `init`, `projects create` | `create_project` |
| Delete a project; its name stays reserved for 90 days | `DELETE /v1/projects/{project}` | `project.delete` | `projects rm` | `delete_project` |
| A project | `GET /v1/projects/{project}` | `project` | `link`, `plan`, `projects get` | `get_project` |
| Change branches, visibility, sleep and the hosted badge of a project | `PATCH /v1/projects/{project}` | `project.update`, `visibility.set` | `badge`, `git connect`, `git disconnect`, `projects set`, `sleep set`, `visibility set` | `update_project` |
| Add or change a cron job. One that runs changes at once, in every environment; a new one runs after its first deploy | `POST /v1/projects/{project}/cron` | `cron.set` | `cron add` | `add_cron` |
| Recent runs with result, duration and log | `GET /v1/projects/{project}/cron/{service}/runs` | `cronRuns` | `cron ls` | `list_cron_runs` |
| Start a run now | `POST /v1/projects/{project}/cron/{service}/runs` | `cron.run` | `cron run` | `run_cron` |
| Create a Postgres database | `POST /v1/projects/{project}/databases` | no: a database is added like every other service, with service.create | `db create` | `create_database` |
| Every backup of a database that is kept, from the newest | `GET /v1/projects/{project}/databases/{service}/backups` | `backups` | `db backups ls` | `list_backups` |
| Take a backup now | `POST /v1/projects/{project}/databases/{service}/backups` | `database.backup` | `db backups create` | `create_backup` |
| Cancel a restore that waits for its turn. One that has begun goes on, and is refused | `DELETE /v1/projects/{project}/databases/{service}/restore` | `database.restore.cancel` | `db cancel-restore` | `cancel_restore` |
| Restore one backup of a database. What is written until it ends is replaced | `POST /v1/projects/{project}/databases/{service}/restore` | `database.restore` | `db restore` | `restore_database` |
| Deploys of a project, newest first | `GET /v1/projects/{project}/deploys` | `deploys` | `deploys ls` | `list_deploys` |
| Deploy to development, production or a preview | `POST /v1/projects/{project}/deploys` | `deploy.redeploy`, `project.deploy` | `deploy` | `deploy` |
| Add a domain and get its records | `POST /v1/projects/{project}/domains` | `domain.add` | `domains add` | `add_domain` |
| Previews with branch, commit and address | `GET /v1/projects/{project}/previews` | `previews` | `previews ls` | `list_previews` |
| Remove a preview | `DELETE /v1/projects/{project}/previews/{preview}` | `preview.delete` | `previews rm` | `delete_preview` |
| Make one preview public or private | `PATCH /v1/projects/{project}/previews/{preview}` | `preview.visibility` | `previews visibility` | `set_preview_visibility` |
| Databases that were removed, how long they can be brought back and when their backups are deleted | `GET /v1/projects/{project}/removed-databases` | `removedDatabases` | `db removed` | `list_removed_databases` |
| Bring a removed database back with the data it had, closed to the internet | `POST /v1/projects/{project}/removed-databases/{id}/return` | `database.return` | `db return` | `return_database` |
| Go back to one of the last 10 deploys, with the command and the schedule it had. Variables, addresses and size stay as they are now | `POST /v1/projects/{project}/rollback` | `deploy.rollback` | `rollback` | `rollback` |
| Services of a project | `GET /v1/projects/{project}/services` | `services` | `cron ls`, `plan`, `services ls` | `list_services` |
| Add a site, API, worker, database, cron job or container | `POST /v1/projects/{project}/services` | `service.create` | `services add` | `add_service` |
| Remove a service; a database can be brought back for 7 days | `DELETE /v1/projects/{project}/services/{service}` | `service.delete` | `cron rm`, `services rm` | `remove_service` |
| A service | `GET /v1/projects/{project}/services/{service}` | `fileRules` | `services get` | `get_service` |
| Change the folder, address, command, schedule or size of a service | `PATCH /v1/projects/{project}/services/{service}` | **missing**, 00b5e2/dash#136 | `services set` | `update_service` |
| Close a service; only its project reaches it | `POST /v1/projects/{project}/services/{service}/close` | `service.close` | `services close` | `close_service` |
| Give a service the variables of another | `POST /v1/projects/{project}/services/{service}/link` | `service.link` | `services link` | `link_service` |
| Recent logs | `GET /v1/projects/{project}/services/{service}/logs` | `logs` | `logs` | `get_logs` |
| Requests, latency, CPU, memory and disk | `GET /v1/projects/{project}/services/{service}/metrics` | `metrics` | `metrics` | `get_metrics` |
| Open a service at its address | `POST /v1/projects/{project}/services/{service}/open` | `service.open` | `services open` | `open_service` |
| Public links that still work | `GET /v1/projects/{project}/share-links` | `publicLinks` | `links ls` | `list_share_links` |
| A public link to development or a preview that expires | `POST /v1/projects/{project}/share-links` | `link.create` | `links create` | `create_share_link` |
| Close a public link at once | `DELETE /v1/projects/{project}/share-links/{id}` | `link.close` | `links rm` | `revoke_share_link` |
| Get an address to upload a folder to, to deploy it without GitHub | `POST /v1/projects/{project}/uploads` | **missing**, 00b5e2/dash#137 | `deploy` | no: the hosted server has no folder to send |
| Names, environment and date; no secret values | `GET /v1/projects/{project}/variables` | `variables` | `env ls`, `env pull` | `list_variables` |
| Set or rotate a variable; secrets are write only | `POST /v1/projects/{project}/variables` | `variable.set` | `env set` | `set_variable` |
| Import a .env file, every value as a secret | `POST /v1/projects/{project}/variables/import` | `variable.import` | `env import` | `import_variables` |
| Remove a variable from one environment | `DELETE /v1/projects/{project}/variables/{key}` | `variable.delete` | `env rm` | `delete_variable` |
| Value of a variable that isn't secret | `GET /v1/projects/{project}/variables/{key}` | no: the list of variables already shows each value that is not secret | `env get` | `get_variable` |
| Who can open each environment | `GET /v1/projects/{project}/visibility` | `visibility` | `projects get`, `visibility` | `get_visibility` |
| End the access of this session now: its access token and the cookies of private addresses | `POST /v1/sign-out` | `signOut` | `logout` | no: ends the login of a browser; a token is ended with revoke_token |
| Tokens and their scopes | `GET /v1/tokens` | `tokens` | `tokens ls` | `list_tokens` |
| Create a scoped token, shown once | `POST /v1/tokens` | `token.create` | `tokens create` | `create_token` |
| Revoke a token at once | `DELETE /v1/tokens/{name}` | `token.revoke` | `tokens revoke` | `revoke_token` |
| Change what a token asks a person for | `PATCH /v1/tokens/{name}` | `token.approvals` | no: a token never changes what it has to ask for: only in the web | no: only a person in the console changes what a token asks for |
| Seats and cubes | `GET /v1/usage` | `usage` | `usage` | `get_usage` |
| Ask for more cubes | `POST /v1/usage/requests` | `cubes.request` | `resources request` | `request_cubes` |
| Who, or which token, is calling | `GET /v1/whoami` | `me`, `memberships` | `login`, `org ls`, `whoami` | `whoami` |
