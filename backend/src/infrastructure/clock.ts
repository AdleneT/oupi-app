import { Clock } from '../domain/ports/clock';

export class SystemClock implements Clock {
  now(): Date {
    return new Date();
  }
}

export class FakeClock implements Clock {
  constructor(private current: Date) {}
  now(): Date {
    return new Date(this.current);
  }
  set(at: Date) {
    this.current = at;
  }
  advance(ms: number) {
    this.current = new Date(this.current.getTime() + ms);
  }
}
