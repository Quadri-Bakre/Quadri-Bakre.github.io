---
title: Automation & Scripting
summary: Python tooling for commissioning and monitoring. Afara reads the project's asset register, checks the installed equipment against it and keeps watching it after handover. Python, PostgreSQL, Docker and Git, with automatic tests on Linux, Mac and Windows.
related:
  - afara
---
## How I approach it
1. **Automate the repetitive checks.** Logging into every device to check firmware, VLANs, PoE and errors is slow and easy to get wrong by hand.
2. **Start from the asset register.** The spreadsheet every project already keeps is the source of truth. Afara checks it for mistakes before anything is saved, then checks the real equipment against it.
3. **Build tools that fit the job.** The first version of Afara logged into network and AV devices over SSH and HTTP, audited them, backed up their configurations and produced commissioning reports. Version 2, now in development and beta testing, turns it into an always-on platform that watches every device and keeps its history.
4. **Secure by default.** Sign-in and an activity record, device passwords never stored, uploaded registers encrypted, and automatic tests on every change.

## Why I work this way
I built Afara because manual audits and checklists took too long and depended on the engineer remembering every step. Automating them makes the checks consistent on every project and frees time for the work that needs an engineer.

## Tools I use
Python, PostgreSQL, Docker, Git and GitHub Actions. Netmiko and Paramiko for talking to network equipment.
