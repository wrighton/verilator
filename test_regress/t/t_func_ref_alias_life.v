// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A value assigned to an argument passed by reference, or to a variable one aliases, is read
// through another reference to it before it is assigned again (IEEE 1800-2023 13.5.2)
class Holder;
  int f;
  function int readVia(const ref int r);
    f = 71;
    readVia = r;
    f = 73;
  endfunction
  function int readUnder(const ref int r, input bit c);
    f = 81;
    if (c) readUnder = r;
    f = 83;
  endfunction
  function int writeVia(ref int r);
    f = 91;
    r = 92;
    writeVia = f;
  endfunction
  function int thenRead(const ref int r, input bit c);
    f = 11;
    if (c) begin
      thenRead = r;
      f = 12;
    end
    else begin
      thenRead = 0;
      f = 13;
    end
  endfunction
  function int elseRead(const ref int r, input bit c);
    f = 21;
    if (c) begin
      elseRead = 0;
      f = 22;
    end
    else begin
      elseRead = r;
      f = 23;
    end
  endfunction
  function int nestedRead(const ref int r, input bit c, input bit d);
    f = 31;
    if (c) begin
      if (d) nestedRead = r;
      else nestedRead = 0;
      f = 32;
    end
    else begin
      nestedRead = 0;
      f = 33;
    end
  endfunction
  function int refThenMember(ref int r);
    r = 41;
    refThenMember = f;
    r = 43;
  endfunction
  function int writePart(ref int r);
    f = 0;
    r[0] = 1'b1;
    writePart = f;
  endfunction
  function int writeUnder(ref int r, input bit c);
    f = 5;
    if (c) r = 6;
    writeUnder = f;
  endfunction
  function int readSecond(input int a, const ref int r);
    f = a;
    readSecond = r;
    f = 0;
  endfunction
endclass

class Statics;
  static int sg;
  static int sx;
  // A system function reading and writing its seed through the argument
  static function int uniform(ref int seed);
    sx = 12345;
    uniform = $dist_uniform(seed, 1, 1000000);
    sx = 77;
  endfunction
  static function int random(ref int seed);
    sx = 555;
    random = $random(seed);
    sx = 9;
  endfunction
  static function int readVia(const ref int r);
    sg = 5;
    readVia = r;
    sg = 7;
  endfunction
  static function int writeVia(ref int r);
    sg = 25;
    r = 26;
    writeVia = sg;
  endfunction
  static function int writeUnder(ref int r, input bit c);
    sg = 35;
    if (c) r[1] = 1'b0;
    writeUnder = sg;
  endfunction
  static function int elseRead(const ref int r, input bit c);
    sg = 45;
    if (c) begin
      elseRead = 0;
      sg = 46;
    end
    else begin
      if (!c) elseRead = r;
      sg = 47;
    end
  endfunction
  static function int readUnder(const ref int r, input bit c);
    sg = 15;
    if (c) begin
      readUnder = r;
      sg = 16;
    end
    else begin
      readUnder = 0;
      sg = 17;
    end
  endfunction
endclass

module t;
  int q[$];
  int seen;
  task automatic change(ref int x, ref int u[$], output int s);
    x = 51;
    s = u[0];
    x = 53;
  endtask
  initial begin
    q.push_back(42);
    change(q[0], q, seen);
    `checkd(seen, 51);
    `checkd(q[0], 53);
    begin
      int seed;
      int expected;
      seed = 12345;
      expected = $dist_uniform(seed, 1, 1000000);
      Statics::sx = 6;
      seen = Statics::uniform(Statics::sx);
      `checkd(seen, expected);
      `checkd(Statics::sx, 77);
      seed = 555;
      expected = $random(seed);
      Statics::sx = 6;
      seen = Statics::random(Statics::sx);
      `checkd(seen, expected);
      `checkd(Statics::sx, 9);
    end
    seen = Statics::readVia(Statics::sg);
    `checkd(seen, 5);
    `checkd(Statics::sg, 7);
    seen = Statics::readUnder(Statics::sg, 1'b1);
    `checkd(seen, 15);
    seen = Statics::writeVia(Statics::sg);
    `checkd(seen, 26);
    seen = Statics::writeUnder(Statics::sg, 1'b1);
    `checkd(seen, 33);
    seen = Statics::elseRead(Statics::sg, 1'b0);
    `checkd(seen, 45);
    begin
      automatic Holder h = new;
      h.f = 42;
      seen = h.readVia(h.f);
      `checkd(seen, 71);
      `checkd(h.f, 73);
      seen = h.readUnder(h.f, 1'b1);
      `checkd(seen, 81);
      seen = h.writeVia(h.f);
      `checkd(seen, 92);
      seen = h.readSecond(61, h.f);
      `checkd(seen, 61);
      seen = h.thenRead(h.f, 1'b1);
      `checkd(seen, 11);
      seen = h.elseRead(h.f, 1'b0);
      `checkd(seen, 21);
      seen = h.nestedRead(h.f, 1'b1, 1'b1);
      `checkd(seen, 31);
      seen = h.refThenMember(h.f);
      `checkd(seen, 41);
      seen = h.writePart(h.f);
      `checkd(seen, 1);
      seen = h.writeUnder(h.f, 1'b1);
      `checkd(seen, 6);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
