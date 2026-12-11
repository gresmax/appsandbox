# Maintaining this fork

Keep **Changes in this fork** at the top of `README.md`. Update the relevant entry in the same commit as each fork feature, fix, or behavior change, including changes to the UI, API, and guest components. Revise or remove entries when behavior changes or a feature is removed.

After merging upstream, update the linked upstream revision and compare it with the fork. Remove any entries now fully covered by upstream and describe any differences that remain.

When creating disposable Windows VMs for automated tests, pass `openDisplayOnStart: false` to `vm_create`. Leave the viewer closed unless the test specifically checks opening it. When verifying the Test Mode default itself, pass `testMode: true` and omit the viewer override.
