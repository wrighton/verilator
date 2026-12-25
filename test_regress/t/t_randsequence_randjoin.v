// DESCRIPTION: Verilator: Verilog Test module
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
`define check_within_30_percent(gotv,val) `check_range((gotv), (val) * 70 / 100, (val) * 130 / 100)
// verilog_format: on

module t;

  localparam int COUNT = 1000;

  int x;
  int seq;
  int counts[8];
  string order;

  task prep();
    for (int i = 0; i < COUNT; ++i) counts[i] = 0;
  endtask

  // Count switches between two four-production lists over COUNT rand joins
  task automatic count_switches(input real weight, output int switches);
    string s;
    switches = 0;
    repeat (COUNT) begin
      s = "";
      randsequence(main)
        main: rand join (weight) s1 s2;
        s1: a b c d;
        s2: e f g h;
        a: { s = {s, "a"}; };
        b: { s = {s, "b"}; };
        c: { s = {s, "c"}; };
        d: { s = {s, "d"}; };
        e: { s = {s, "E"}; };
        f: { s = {s, "F"}; };
        g: { s = {s, "G"}; };
        h: { s = {s, "H"}; };
      endsequence
      for (int i = 1; i < 8; ++i) if ((s[i] >= "a") != (s[i-1] >= "a")) ++switches;
    end
  endtask

  initial begin
    prep();

    // rand join
    x = 0;
    randsequence(main)
      main : rand join first second;
      first : { x = x + 20; };
      second : { x = x - 9; } { x = x - 1; };
    endsequence
    `checkd(x, 10);

    prep();
    for (int i = 0; i < COUNT; ++i) begin
      randsequence(main)
        main: rand join count_1 count_2;
        count_1: { ++counts[1]; };
        count_2: { ++counts[2]; };
      endsequence
    end
    `check_within_30_percent(counts[1], COUNT * 1 / 1);
    `check_within_30_percent(counts[2], COUNT * 1 / 1);

    // rand join weight (TODO weight not tested yet)
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      randsequence(main)
        main: rand join (1.0) count_1 count_2;
        count_1: { ++counts[1]; };
        count_2: { ++counts[2]; };
      endsequence
      randsequence(main)
        main: rand join (0.0) count_3 count_4;
        count_3: { ++counts[3]; };
        count_4: { ++counts[4]; };
      endsequence
    end
    `check_within_30_percent(counts[1], COUNT * 1 / 1);
    `check_within_30_percent(counts[2], COUNT * 1 / 1);
    `check_within_30_percent(counts[3], COUNT * 1 / 1);
    `check_within_30_percent(counts[4], COUNT * 1 / 1);

    // rand join weight 1.0 interleaves measurably differently from 0.5
    begin
      int switches_half;
      int switches_one;
      int diff;
      count_switches(0.5, switches_half);
      count_switches(1.0, switches_one);
      diff = switches_one - switches_half;
      if (diff < 0) diff = -diff;
      `check_range(diff, COUNT / 4, 7 * COUNT);
    end

    // rand join weight given by an expression
    begin : weight_expr
      real w;
      int one;
      int interleaved[3];
      string s;
      w = 0.25;
      one = 1;
      for (int i = 0; i < COUNT; ++i) begin
        s = "";
        randsequence(main)
          main: rand join (w * 2) jx jy;
          jx: { s = {s, "x"}; } { s = {s, "x"}; };
          jy: { s = {s, "y"}; } { s = {s, "y"}; };
        endsequence
        if (s != "xxyy" && s != "yyxx") ++interleaved[0];
        s = "";
        randsequence(main)
          main: rand join (w - 0.25) jx jy;
          jx: { s = {s, "x"}; } { s = {s, "x"}; };
          jy: { s = {s, "y"}; } { s = {s, "y"}; };
        endsequence
        if (s != "xxyy" && s != "yyxx") ++interleaved[1];
        s = "";
        randsequence(main)
          main: rand join (one - 1) jx jy;
          jx: { s = {s, "x"}; } { s = {s, "x"}; };
          jy: { s = {s, "y"}; } { s = {s, "y"}; };
        endsequence
        if (s != "xxyy" && s != "yyxx") ++interleaved[2];
      end
      `check_within_30_percent(interleaved[0], COUNT / 4);
      `check_within_30_percent(interleaved[1], COUNT / 2);
      `check_within_30_percent(interleaved[2], COUNT / 2);
    end

    // rand join of a production whose alternative recurses through another production
    begin : join_recursive
      string s;
      for (int i = 0; i < COUNT; ++i) begin
        s = "";
        randsequence(main)
          main: rand join ra rq;
          ra: { s = {s, "x"}; } | rb;
          rb: ra;
          rq: { s = {s, "q"}; };
        endsequence
        if (s != "xq" && s != "qx") `stop;
      end
    end

    // rand join picks one alternative of a production by weight
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      randsequence(main)
        main: rand join alt count_3;
        alt: count_1 := 3 | count_2 := 1 | count_5 := 0;
        count_1: { ++counts[1]; };
        count_2: { ++counts[2]; };
        count_3: { ++counts[3]; };
        count_5: { ++counts[5]; };
      endsequence
    end
    `check_within_30_percent(counts[1], COUNT * 3 / 4);
    `check_within_30_percent(counts[2], COUNT * 1 / 4);
    `checkd(counts[3], COUNT);
    `checkd(counts[5], 0);

    // rand join keeps the order of the picked alternative
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      seq = 0;
      randsequence(main)
        main: rand join alt count_4;
        alt: { seq = seq * 10 + 1; } { seq = seq * 10 + 2; } | { seq = seq * 10 + 3; };
        count_4: { ++counts[4]; };
      endsequence
      if (seq == 12) ++counts[6];
      else if (seq == 3) ++counts[7];
      else `stop;
    end
    `checkd(counts[4], COUNT);
    `check_within_30_percent(counts[6], COUNT * 1 / 2);
    `check_within_30_percent(counts[7], COUNT * 1 / 2);

    // rand join of productions whose other alternative, of weight 0, returns or breaks
    prep();
    randsequence(main)
      main: repeat (COUNT) one;
      one: { seq = 0; } joined {
        if (seq == 123) ++counts[1];
        else if (seq == 132 || seq == 312) ++counts[2];
        else `stop;
      };
      joined: rand join leave_ret leave_brk;
      leave_ret: { seq = seq * 10 + 1; } { seq = seq * 10 + 2; } := 1 | { return; } := 0;
      leave_brk: { seq = seq * 10 + 3; } := 1 | do_brk := 0;
      do_brk: { break; };
    endsequence
    `checkd(counts[1] + counts[2], COUNT);
    `checkd(counts[1] > 0 && counts[2] > 0, 1'b1);

    // recursion of a rand join, which executes the items of the production it joins
    for (int limit = 3; limit <= 7; limit += 4) begin
      x = 0;
      seq = 0;
      randsequence(items)
        items : { ++x; } more;
        more : if (x < limit) main;
        main : rand join items second;
        second : { ++seq; };
      endsequence
      `checkd(x, limit);
      `checkd(seq, limit - 1);
    end

    // A code block is one item, so is not split
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      order = "";
      randsequence(main)
        main: rand join blocks other;
        blocks: { order = {order, "a"}; order = {order, "b"}; } { order = {order, "c"}; };
        other: { order = {order, "x"}; order = {order, "y"}; };
      endsequence
      case (order)
        "abcxy": ++counts[0];
        "abxyc": ++counts[1];
        "xyabc": ++counts[2];
        default: begin `checks(order, "abcxy"); end
      endcase
    end
    for (int i = 0; i < 3; ++i) `check_range(counts[i], 1, COUNT);

    // break ends the randsequence, also from a join in a production of another
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      order = "";
      randsequence(main)
        main: join_all { order = {order, "z"}; };
        join_all: rand join breaks other;
        breaks: { order = {order, "a"}; if (i[0]) break; order = {order, "b"}; } { order = {order, "c"}; };
        other: { order = {order, "x"}; };
      endsequence
      case (order)
        "a": ++counts[0];
        "xa": ++counts[1];
        "abcxz": ++counts[2];
        "abxcz": ++counts[3];
        "xabcz": ++counts[4];
        default: begin `checks(order, "a"); end
      endcase
      `checkd(order.len() < 3, i[0]);
    end
    for (int i = 0; i < 5; ++i) `check_range(counts[i], 1, COUNT);

    // return ends only its production, the others go on
    prep();
    for (int i = 0; i < COUNT; ++i) begin
      order = "";
      randsequence(main)
        main: rand join returns other;
        returns: { order = {order, "a"}; return; order = {order, "b"}; } { order = {order, "c"}; };
        other: { order = {order, "x"}; } { order = {order, "y"}; };
      endsequence
      case (order)
        "axy": ++counts[0];
        "xay": ++counts[1];
        "xya": ++counts[2];
        default: begin `checks(order, "axy"); end
      endcase
    end
    for (int i = 0; i < 3; ++i) `check_range(counts[i], 1, COUNT);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
