import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const source = await readFile(new URL("../../erpnext/public/js/erpdows-language.js", import.meta.url), "utf8");

class Element {
  constructor() { this.children = []; this.attrs = {}; this.disabled = false; }
  append(...children) { this.children.push(...children); }
  prepend(child) { this.children.unshift(child); }
  setAttribute(key, value) { this.attrs[key] = value; }
  getAttribute(key) { return this.attrs[key]; }
  addEventListener(type, callback) { this[type] = callback; }
  querySelector(selector) { return this.children.find(el => "." + el.className === selector) ?? null; }
}

async function fixture({lang="en", user="qa@example.test", dirty=false} = {}) {
  let sidebar = new Element();
  let observer;
  let confirm;
  let reloads = 0;
  let calls = [];
  let errors = [];
  let save = async () => {};
  const f = {
    boot: {lang},
    session: {user},
    db: {set_value: (...args) => {calls.push(args); return save();}},
    confirm: (_msg, yes) => {confirm=yes;},
    msgprint: message => errors.push(message)
  };
  globalThis.window = {frappe:f, cur_frm: {is_dirty: () => dirty}, location:{reload: () => reloads++}};
  globalThis.document = {
    body: new Element(), readyState:"complete", documentElement:{lang},
    createElement: () => new Element(),
    querySelector: s => s === ".body-sidebar-bottom" ? sidebar : sidebar.querySelector(s),
  };
  globalThis.MutationObserver = class {constructor(fn){observer=fn;} observe(){}};
  globalThis.requestAnimationFrame = fn => fn();
  const mod = await import("data:text/javascript;base64,"+Buffer.from(source+"\n// "+Math.random()).toString("base64"));
  return {mod,f,calls,errors,get button(){return sidebar.querySelector(".erpdows-language-switch");},
    get reloads(){return reloads;}, fire(){observer();}, rebuild(){sidebar=new Element();observer();},
    approve(){confirm();}, setSave(fn){save=fn;}};
}
const flush = () => new Promise(resolve=>setImmediate(resolve));
test("normalizes Arabic and English variants", async ()=>{
  const {mod} = await fixture();
  for(const value of ["ar","ar-SA","AR_sa"]) assert.equal(mod.nextLanguage(value),"en");
  for(const value of ["en","en-US","fr",null]) assert.equal(mod.nextLanguage(value),"ar");
});
test("saves only current user then reloads, one shortcut per sidebar", async ()=>{
  const a=await fixture(); a.fire(); assert.equal(a.button.lang,"ar");
  a.button.click(); await flush(); assert.deepEqual(a.calls,[["User","qa@example.test","language","ar"]]);assert.equal(a.reloads,1);
});
test("Arabic selects English", async ()=>{
  const a=await fixture({lang:"ar"});assert.equal(a.button.lang,"en");
  a.button.click();await flush();assert.equal(a.calls[0][3],"en");
});
test("Guest receives no shortcut", async ()=>{
  const a=await fixture({user:"Guest"});assert.equal(a.button,null);
});
test("dirty form requires confirmation and stale user cannot be changed", async ()=>{
  const a=await fixture({dirty:true});a.button.click();assert.equal(a.calls.length,0);
  a.f.session.user="other@example.test";a.approve();await flush();assert.equal(a.calls.length,0);
});
test("dirty form proceeds after confirmation for same user", async ()=>{
  const a=await fixture({dirty:true});a.button.click();a.approve();await flush();assert.equal(a.calls.length,1);
});
test("failed save permits retry after sidebar is rebuilt and prevents duplicate saves", async ()=>{
  const a=await fixture(); let reject;
  a.setSave(()=>new Promise((_resolve,r)=>{reject=r;}));
  a.button.click();a.rebuild();assert.equal(a.button.disabled,true);a.button.click();
  assert.equal(a.calls.length,1);reject(Error("request failed"));await flush();
  assert.equal(a.button.disabled,false);assert.equal(a.errors.length,1);assert.equal(a.reloads,0);
  a.setSave(async()=>{});a.button.click();await flush();assert.equal(a.calls.length,2);assert.equal(a.reloads,1);
});
