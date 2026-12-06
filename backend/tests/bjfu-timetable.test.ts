import { readFileSync } from 'node:fs';
import { expect, it } from 'vitest';
import { parseBjfuTimetable } from '../src/school/bjfu-timetable';

const fixtures = new URL('../../contracts/jwxt/fixtures/', import.meta.url);
const expected = JSON.parse(readFileSync(new URL('../expected/expected.json', fixtures), 'utf8')).fixtures;

it('matches the shared iOS/Android undergraduate timetable fixtures', () => {
  for (const [name, value] of Object.entries(expected)) {
    const fixture = value as { kind: string; result: string; courses: unknown; error: string };
    if (fixture.kind !== 'timetable') continue;
    const html = readFileSync(new URL(name, fixtures), 'utf8');
    if (fixture.result === 'error') {
      try {
        parseBjfuTimetable(html);
        throw new Error('Parser incorrectly accepted ' + name);
      } catch (error) { expect(error).toMatchObject({ code: fixture.error }); }
    } else {
      expect(parseBjfuTimetable(html)).toEqual({
        result: fixture.result === 'verified_empty' ? 'verified-empty' : 'records',
        courses: fixture.courses,
      });
    }
  }
});

it('recognizes the header and empty practice row used for a not-yet-scheduled term', () => {
  const header = '<tr><th></th>' + ['一', '二', '三', '四', '五', '六', '日'].map(d => '<th>星期' + d + '</th>').join('') + '</tr>';
  const before = '<table id="kbtable">' + header;
  const program = '<tr><th>实验实习安排:</th><td colspan="7"></td></tr>';
  expect(parseBjfuTimetable(before + program + '</table>')).toEqual({ result: 'verified-empty', courses: [] });
  expect(() => parseBjfuTimetable(before + '</table>')).toThrow('无法确认');
  expect(() => parseBjfuTimetable(before + program.replace('</td>', '内容</td>') + '</table>')).toThrow('无法确认');
});

it('merges adjacent periods per teaching week and keeps a separate nonconsecutive meeting', () => {
  const block = (index: number, weeks: string) =>
    `<div id="kbcontent_1_${index}">森林生态学<br>王老师<br>${weeks}<br>二教205</div>`;
  const parsed = parseBjfuTimetable(block(1, '1-2周') + block(2, '2周') + block(4, '1-2周'));
  expect(parsed.courses.map(c => [c.duration, c.weeks])).toEqual([
    [[1, 2], [1]], [[6, 7], [1, 2]], [[1, 2, 3, 4], [2]],
  ]);
});
