# Order: custom process for the Azure DevOps project

Email template to order the inherited (custom) Agile process for the project **before the setup starts** (see [README – Before you start](../README.md#before-you-start-order-a-custom-process)). It is based on a request that was sent and fulfilled for an earlier project.

How to use:

- `python "./Setup Project/scripts/docs/render_docs.py"` writes this mail with the values of `Configuration.md` filled in to `generated/docs/Order-Custom-Process.md`. Without the script, replace the `{{...}}` placeholders by hand with the values of `Configuration.md`.
- Replace the remaining `<...>` placeholders: the mailbox of the team that manages Azure DevOps processes in your organization, the internal guideline (or remove that sentence) and your name.
- Use the process name of your organization's naming convention (for example `AGILE – <project>`) and enter the same name as `ProcessName` in `Configuration.md`.
- Points 3-5 of the list are optional: remove those that you already have or that your organization does not grant. Without point 3 the process owner has to run phase 3 of the setup.

---

**To:** <Azure DevOps / DevSecOps team mailbox>
**Subject:** Azure DevOps – custom process for the project {{Project}}

Hello DevOps team,

I am the administrator and owner of the Azure DevOps project:
{{ProjectUrl}}

As described in <link to the internal guideline "Adding a custom field to a process">, I would like to have a custom process based on the **Agile** template created and assigned to our project.

I propose the name **{{ProcessName}}**, in line with the naming convention used for similar existing processes.

Could you please:

1. create the inherited process **{{ProcessName}}** based on Agile, used exclusively by this project,
2. assign the project **{{Project}}** to this process,
3. grant me edit permission on this process ("Edit process"), so that our team can maintain the work item types, states, fields and rules of the project itself,
4. allow the creation of the organization-wide custom fields with the prefix **{{ProjectShortName}}** (for example `Custom.{{ProjectShortName}}RAG`),
5. install the free Marketplace extension "Personas" (`agile-extensions.personas`) in the organization, if it is not installed yet.

Background: we steer the project {{ProjectName}} with the native work item types Risk, Blocker, Decision and Workstream Status, with boards and dashboards per workstream.

If you need any additional information from my side, please let me know.

Kind regards,
<your name>
