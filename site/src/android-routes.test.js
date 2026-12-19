import {expect,it} from 'vitest';
import {readFileSync} from 'node:fs';

it('deploys public Android release endpoints through Pages Functions',()=>{
  const routes=JSON.parse(readFileSync('public/_routes.json','utf8'));
  const matches=(pattern,path)=>new RegExp('^'+pattern.replaceAll('*','.*')+'$').test(path);
  for(const path of ['/api/releases/android/latest','/api/releases/android/download']){
    expect(routes.include.some(pattern=>matches(pattern,path))).toBe(true);
    expect(routes.exclude.some(pattern=>matches(pattern,path))).toBe(false);
  }
});
