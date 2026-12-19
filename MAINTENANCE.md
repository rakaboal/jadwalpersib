# Maintaining JadwalPersib

These changes are in the local project. GitHub and Cloudflare will keep using their published versions until a release is approved.

## What the time means

- The time below the season is when the displayed data last changed. All phones show Bandung time (WIB). A successful check without changes leaves it alone.
- The automatic checker writes the time of each completed check to the summary of that run in GitHub Actions. Open **Auto Update Data JadwalPersib** and look for the newest summary containing **Pemeriksaan berhasil**. A green run marked **Dilewati** did not contact the sources. The admin button links to the run.
- **Pembaruan tertunda** means the browser could not refresh safely. It keeps the previous view. **Masih memakai data sebelumnya** lists sections kept from an earlier import. A fresh score can appear alongside an older table.
- The browser can only see published files. A failed import or failed deployment is visible in GitHub or Cloudflare, even if the previous file still loads on the phone.

## Check an update

1. In GitHub Actions, open the relevant run. Read the summary and any yellow warnings. A red step identifies a failure. Check whether the importer ran, whether the data passed the checks and whether a commit reached main.
2. If the schedule or squad is empty, an ID repeats, or a list loses more than a quarter of its entries, the update stops. Compare with the previous version. The 25% rule is a precaution for incomplete downloads. Review it at a season change. A smaller competition table also needs review at a format change.
3. If GitHub has new data, check the Cloudflare build for that same commit. An unchanged file needs no new build. A failed push after a concurrent change requires checking main first and rerunning with current data. Never force the push.
4. Compare the public homepage, [public match file](https://jadwalpersib.fans/data/persib_data.json) and an already-open phone. Confirm the teams, kickoff, score and date. A failed update can leave the old version visible.

## Test without publishing

- Run **Preview-Phone.command** on the Mac for the same Wi-Fi. Open **Test scores** for the simulator. Use **Preview-HTTPS.command** for installation and a push test on your own phone. The HTTPS preview needs the local tools in .preview-tools. Keep its temporary link private. A restart creates a new address and requires a fresh preview installation.
- Run **bash scripts/test.sh** from the project folder for offline checks. The tests use temporary data, a simulated match clock and a local Git repository. The build runs in a temporary directory. The warning about previous standings in the simulated failure is expected.
- After the workflow is published, **JadwalPersib checks** runs on pull requests and relevant code pushes. Check the result before releasing. These checks do not automatically block a Cloudflare deployment.
- **Update-Data.command** fetches real information. Enter saves on the Mac, BATAL cancels and TERBITKAN is a publication request. See [the Indonesian guide](PANDUAN_DATA_OVERRIDE.md).

## Before releasing

The repository targets main for automated data updates. The Worker is jadwalpersib. The build command is **sh scripts/build_dist.sh** and prepares **dist/**. Worker settings are in wrangler.jsonc. Verified in Cloudflare on 19 December 2026. The connected repository is rakaboal/jadwalpersib, production branch main, deploy command **npx wrangler deploy**. Version **fa6a02ba** was serving all traffic. Recheck the active version before publishing because an automatic update can change it.

1. Check the changes selected for release and verify that the latest match data on GitHub is included. Avoid release during a match.
2. In Cloudflare, open Workers & Pages, jadwalpersib, Deployments. Record the last working version ID, its Git commit and the current fixture. Confirm the build settings before publishing.
3. Once approved, publish the reviewed release. Verify GitHub checks, the matching Cloudflare deployment and the public match card. Check the first scheduled run that actually imports data.

## If a release breaks the site

1. Identify the last working deployment from the release notes and Cloudflare history. For a data-only issue, first check whether a corrected data import is enough.
2. For an approved rollback, select the verified working version in Deployments and use Cloudflare's rollback action. This changes the live website. Do not select a version by age alone.
3. Recheck both domains, match time, reminder data and the installed app. A rollback can restore old static files. It does not undo database changes or fix the code in GitHub.
4. Correct the source on main before the next automatic build can reintroduce the fault. Record what happened and add a test for it.

See [Cloudflare's rollback guide](https://developers.cloudflare.com/workers/versions-and-deployments/rollbacks/).
