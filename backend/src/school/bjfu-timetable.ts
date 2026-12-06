import { parse, type DefaultTreeAdapterTypes as Html } from 'parse5';

type Placement = { dayOfWeek: number; duration: number[] };
type Course = Placement & {
  courseName: string;
  teacher: string;
  classInfo: string;
  room: string;
  location: string;
  weeks: number[];
};
export type TimetableResult =
  | { result: 'records'; courses: Course[] }
  | { result: 'verified-empty'; courses: [] };

const weekdays = ['星期一', '星期二', '星期三', '星期四', '星期五', '星期六', '星期日'];
const slots = [[1, 2], [3, 4], [5], [6, 7], [8, 9], [10, 11], [12]];
const buildings = new Map([
  ...['教', '第一教学楼', '一教学楼', '一教', '一教楼'].map(s => [s, '一教'] as const),
  ...['第二教学楼', '二教学楼', '二教', '二教楼'].map(s => [s, '二教'] as const),
  ...['第三教学楼', '三教学楼', '三教', '三教楼'].map(s => [s, '三教'] as const),
  ...['A', 'B', 'C'].flatMap(c => [c, c + '座', '学研' + c + '座'].map(s => [s, '学研' + c + '座'] as const)),
  ['计算中心-', '学研A座'],
]);

class TimetableParseError extends Error {
  constructor(readonly code: 'timetable_table_not_found' | 'table_rows_unparseable' | 'semester_mismatch') {
    super('无法确认本科教务课表的数据结构。');
  }
}

function malformed(): never { throw new TimetableParseError('table_rows_unparseable'); }
const attr = (el: Html.Element, name: string) => el.attrs.find(a => a.name === name)?.value ?? '';
const isElement = (n: Html.ChildNode): n is Html.Element => 'tagName' in n;
const children = (n: Html.ParentNode) => n.childNodes.filter(isElement);
const hasClass = (el: Html.Element, name: string) => attr(el, 'class').split(/\s+/).includes(name);

function* descendants(root: Html.ParentNode): Generator<Html.Element> {
  for (const element of children(root)) {
    yield element;
    yield* descendants(element);
  }
}

function* tokens(root: Html.ParentNode): Generator<string> {
  for (const node of root.childNodes) {
    if ('value' in node && node.nodeName === '#text') {
      const text = node.value.trim();
      if (text) yield text;
    } else if (isElement(node) && !['script', 'style', 'template'].includes(node.tagName)) {
      if (node.tagName === 'hr') yield '---';
      else yield* tokens(node);
    }
  }
}

const textOf = (node: Html.ParentNode) => [...tokens(node)].join(' ').replace(/\s+/g, ' ').trim();

function numberRange(start: number, end: number, max: number): number[] {
  return start >= 1 && start <= end && end <= max
    ? Array.from({ length: end - start + 1 }, (_, i) => i + start) : [];
}

function parseWeeks(source: string): number[] {
  const compact = source.replace(/\s+/g, '').replace(/\d+(?:-\d+)?节/g, '');
  const weeks = new Set<number>();
  for (const token of compact.matchAll(/(\d+)(?:-(\d+))?/g)) {
    const range = numberRange(Number(token[1]), Number(token[2] ?? token[1]), 20);
    if (!range.length) return [];
    for (const week of range) weeks.add(week);
  }
  return [...weeks].filter(w => compact.includes('单') ? w % 2 === 1 : !compact.includes('双') || w % 2 === 0)
    .sort((a, b) => a - b);
}

function placementFromId(block: Html.Element): Placement | undefined {
  const match = attr(block, 'id').match(/^kbcontent_(\d+)_(\d+)(?:_|$)/);
  if (!match) return undefined;
  const [dayOfWeek, index] = [Number(match[1]), Number(match[2])];
  if (dayOfWeek < 1 || dayOfWeek > 7 || index < 1 || index > 24) return undefined;
  const explicit = textOf(block).match(/(?:第)?(\d{1,2})\s*-\s*(\d{1,2})\s*节/);
  const duration = explicit ? numberRange(Number(explicit[1]), Number(explicit[2]), 24) : undefined;
  return { dayOfWeek, duration: duration?.length ? duration : slots[index - 1] ?? [index] };
}

function parseCourse(items: string[], placement: Placement): Course {
  const [courseName, ...details] = items;
  if (!courseName) return malformed();
  let teacher = '未知', rawRoom = '', weekText = '';
  for (const [i, item] of details.entries()) {
    if (i === 0 && !/^\d/.test(item) && !item.includes('周')) teacher = item;
    else if (item.includes('周') || (!weekText && /^\d/.test(item))) weekText = item;
    else if (!item.includes('节')) rawRoom = item;
  }
  const weeks = parseWeeks(weekText);
  if (!weeks.length) return malformed();
  const cleanRoom = rawRoom.replace(/\s+/g, '');
  const firstDigit = cleanRoom.search(/\d/);
  const prefix = firstDigit < 0 ? cleanRoom : cleanRoom.slice(0, firstDigit);
  const room = firstDigit < 0 ? cleanRoom : cleanRoom.slice(firstDigit);
  const location = firstDigit < 0 ? cleanRoom : buildings.get(prefix) ?? prefix;
  return { courseName, teacher, classInfo: '', room: room || '未知', location: location || room, weeks, ...placement };
}

function parseBlock(block: Html.Element, placement: Placement): Course[] {
  const segments: string[][] = [[]];
  for (const value of tokens(block)) {
    if (value.includes('---')) segments.push([]);
    else segments.at(-1)!.push(value);
  }
  return segments.filter(group => group.length).map(group => parseCourse(group, placement));
}

function isUnspanned(cell: Html.Element, allowColspan = false): boolean {
  return ['', '1'].includes(attr(cell, 'rowspan')) && (allowColspan || ['', '1'].includes(attr(cell, 'colspan')));
}

function tableCourses(table: Html.Element): Course[] {
  const [header, ...body] = [...descendants(table)].filter(el => el.tagName === 'tr');
  const heading = header ? children(header) : [];
  if (heading.length !== 8 || !heading.every(cell => isUnspanned(cell))
    || !heading.slice(1).every((cell, i) => textOf(cell) === weekdays[i])) return malformed();
  if (body.length === 1) {
    const [label, detail, ...rest] = children(body[0]);
    if (label?.tagName === 'th' && detail?.tagName === 'td' && !rest.length && textOf(label) === '实验实习安排:'
      && attr(detail, 'colspan') === '7' && isUnspanned(label) && isUnspanned(detail, true)
      && !textOf(detail) && !children(detail).length) return [];
  }
  const rows = body.map(children).filter(cells => cells[0] && !textOf(cells[0]).includes('实验实习安排'));
  if (rows.length !== slots.length) return malformed();
  return rows.flatMap((cells, i) => {
    const duration = slots[i];
    if (cells.length !== 8 || !cells.every(cell => isUnspanned(cell))
      || textOf(cells[0]).replace(/\s/g, '') !== duration.join('') + '节') return malformed();
    return cells.slice(1).flatMap((cell, day) => {
      const blocks = [...descendants(cell)].filter(el => hasClass(el, 'kbcontent'));
      if (!textOf(cell)) return [];
      if (blocks.length !== 1 || !textOf(blocks[0])) return malformed();
      const courses = parseBlock(blocks[0], { dayOfWeek: day + 1, duration });
      return courses.length ? courses : malformed();
    });
  });
}

function combineCourses(records: Course[]): Course[] {
  const byWeek = new Map<string, Course>();
  for (const record of records) {
    for (const week of record.weeks) {
      const key = JSON.stringify([record.courseName, record.teacher, record.classInfo, record.room, record.location, record.dayOfWeek, week]);
      const previous = byWeek.get(key);
      if (previous) previous.duration.push(...record.duration);
      else byWeek.set(key, { ...record, weeks: [week], duration: [...record.duration] });
    }
  }
  const merged = new Map<string, Course>();
  for (const course of byWeek.values()) {
    const runs: number[][] = [];
    for (const period of [...new Set(course.duration)].sort((a, b) => a - b)) {
      const last = runs.at(-1);
      if (last && period === last.at(-1)! + 1) last.push(period);
      else runs.push([period]);
    }
    const { weeks, ...courseInfo } = course;
    for (const duration of runs) {
      const placement = { ...courseInfo, duration };
      const key = JSON.stringify(placement);
      const previous = merged.get(key);
      if (previous) previous.weeks.push(...weeks);
      else merged.set(key, { ...placement, weeks: [...weeks] });
    }
  }
  return [...merged.values()].map(course => ({ ...course, weeks: course.weeks.sort((a, b) => a - b) }));
}

export function parseBjfuTimetable(html: string, expectedSemester?: string): TimetableResult {
  if (html.length > 2_000_000) return malformed();
  const elements = [...descendants(parse(html, { scriptingEnabled: false }))];
  if (expectedSemester) {
    const termSelectors = elements.filter(el => el.tagName === 'select' && attr(el, 'name') === 'xnxq01id');
    const selected = termSelectors.flatMap(el => [...descendants(el)].filter(option =>
      option.tagName === 'option' && option.attrs.some(attribute => attribute.name === 'selected'),
    ));
    const hidden = selected.length ? [] : elements.filter(el => el.tagName === 'input'
      && attr(el, 'name') === 'xnxq01id' && attr(el, 'type').toLowerCase() === 'hidden');
    const indicated = selected.length ? selected : hidden;
    if (indicated.length !== 1 || attr(indicated[0], 'value').trim() !== expectedSemester) {
      throw new TimetableParseError('semester_mismatch');
    }
  }
  const table = elements.find(el => el.tagName === 'table' && attr(el, 'id') === 'kbtable');
  let courses: Course[];
  if (table) {
    courses = tableCourses(table);
  } else {
    const blocks = elements.filter(el => attr(el, 'id').startsWith('kbcontent_') || hasClass(el, 'kbcontent'));
    if (!blocks.length) throw new TimetableParseError('timetable_table_not_found');
    courses = blocks.flatMap(block => {
      const placement = placementFromId(block);
      return placement ? parseBlock(block, placement) : [];
    });
    if (!courses.length && blocks.some(block => textOf(block))) return malformed();
  }
  return courses.length ? { result: 'records', courses: combineCourses(courses) } : { result: 'verified-empty', courses: [] };
}
