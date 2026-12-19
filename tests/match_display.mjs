// Run the app's real match and refresh functions with a clock and an offline sample.
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const read = file => readFileSync(new URL('../'+file,import.meta.url),'utf8');
const saved = JSON.parse(read('data/persib_data.json'));
const scripts = [...read('index.html').matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)];
for (const block of scripts) new vm.Script(block[1]);
const elements = {};
const element = id => elements[id] ??= {classList:{add(){},remove(){},toggle(){}}};
let now = Date.parse('2026-12-19T17:30:00Z');
let response;
const sample = structuredClone(saved);
const match = sample.next_match;
Object.assign(match,{is_live:false,is_halftime:false,live_label:null,halftime_score_str:null,
  kickoff_utc:new Date(now+60000).toISOString()});
sample.recent_finished_match=null;
const context = vm.createContext({
  window:{PERSIB_DATA:sample,addEventListener(){}},
  document:{hidden:false,addEventListener(){},getElementById:element},
  location:{protocol:'https:'}, console:{warn(){}}, AbortController,
  Date:class extends Date {
    constructor(...args){super(...(args.length ? args : [now]));}
    static now(){return now;}
  },
  setTimeout(){},clearTimeout(){},setInterval(){},clearInterval(){},
  fetch:async()=>({ok:true,json:async()=>structuredClone(response)})
});
const run = source => vm.runInContext(source,context);
run(scripts.at(-1)[1]);
run(`
  renderPlayers = renderMatches = renderStandings = renderForm = initPushReminder =
    renderHeroBroadcast = renderHeroGoals = startMatchUpdates = () => {};
  fetchAndApplyLiveSquadOverrides = () => new Promise(() => {});
`);
await run('initApp()');
const mode = () => run('displayedMode');
const score = () => element('hero-vs-badge').innerText;
assert.equal(mode(),'UPCOMING');
assert.match(run('formatDataTime("2026-12-19T17:30:00Z")'),/20 Des.*00:30 WIB/);
console.log('PASS schedule loads without player service, WIB date crosses midnight');
now += 60000;
run('renderActiveHeroCard()');
assert.equal(mode(),'ONGOING');
response = structuredClone(sample);
Object.assign(response.next_match,{is_live:true,is_halftime:true,score_str:'1 - 2',halftime_score_str:'1 - 2'});
await run('refreshMatchData()');
assert.equal(mode(),'HALFTIME');
assert.equal(score(),'1 - 2');
const valid = structuredClone(response);
response.matches = [];
await run('refreshMatchData()');
assert.equal(score(),'1 - 2');
assert.match(element('data-notice').textContent,/tertunda/);
response = valid;
response.next_match.is_halftime = false;
response.next_match.score_str = null;
await run('refreshMatchData()');
assert.equal(mode(),'SECOND_HALF');
assert.match(element('hero-countdown-strip').innerHTML,/Skor HT: 1 - 2/);
assert.equal(element('data-notice').textContent,'');
now += 151*60000;
run('renderActiveHeroCard(false)');
assert.equal(mode(),'WAITING');
Object.assign(response.next_match,{is_live:false,halftime_score_str:null});
await run('refreshMatchData()');
assert.equal(mode(),'WAITING');
response.recent_finished_match = {...response.next_match,display_until_utc:new Date(now+3600000).toISOString()};
response.next_match.kickoff_utc = new Date(now+86400000).toISOString();
await run('refreshMatchData()');
assert.equal(mode(),'POST_FT_HOLD');
assert.equal(score(),'—');
response.recent_finished_match.score_str='0 - 0';
await run('refreshMatchData()');
assert.equal(score(),'0 - 0');
now += 3600000;
run('renderActiveHeroCard(false)');
assert.equal(mode(),'UPCOMING');
console.log('PASS kickoff, HT, failed refresh, second half, late data, unknown score, 0–0 and expiry');
