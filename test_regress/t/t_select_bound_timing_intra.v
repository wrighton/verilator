// DESCRIPTION: Verilator: Verilog Test module
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int arr[5];

  task automatic intra(input int i);
    time t = $time;
    arr[i] = #1 i;
    #1;
    if (i < 5) `checkh(arr[i], i);
    `checkh($time, t + 2);
  endtask

  function automatic int set(input int i, output int o);
    o = i;
    return i + 1;
  endfunction

  int index;
  int value;
  int called;
  int by_event[5];
  int by_output[5];
  int by_target[5];
  int targets[4];
  bit [10:0] bits;
  bit [10:0] parts;
  bit matched;
  event e;

  // The value is evaluated before the wait, the target selected after it (IEEE 1800-2023 9.4.5)
  task automatic moving(input int from, input int to);
    time t = $time;
    arr = '{default: 0};
    by_event = '{default: 0};
    by_output = '{default: 0};
    by_target = '{default: 0};
    targets = '{default: 0};
    bits = 0;
    parts = 0;
    matched = 0;
    index = from;
    value = 5;
    called = 0;
    fork
      begin
        #1;
        index = to;
        value = 6;
        #1;
        ->e;
      end
      arr[index] = #2 value;
      by_event[index] = @(e) value;
      begin
        called = #2 set(value, by_output[index]);
        matched = called ==? 32'b11?;
      end
      targets[unsigned'(2'(set(1, by_target[index])))] = #2 value;
      bits[index*2] = #2 1'b1;
      parts[index*2+:2] = #2 2'b11;
    join
    foreach (arr[i]) `checkh(arr[i], (i == to) ? 5 : 0);
    foreach (by_event[i]) `checkh(by_event[i], (i == to) ? 5 : 0);
    foreach (by_output[i]) `checkh(by_output[i], (i == from) ? 5 : 0);
    foreach (by_target[i]) `checkh(by_target[i], (i == to) ? 1 : 0);
    foreach (targets[i]) `checkh(targets[i], (i == 2) ? 5 : 0);
    `checkh(called, 6);
    `checkh(matched, 1'b1);
    `checkh(bits, 11'(1 << (to * 2)));
    `checkh(parts, 11'(3 << (to * 2)));
    `checkh($time, t + 2);
  endtask

  initial begin
    intra(0);
    intra(7);
    intra(4);
    intra(1);
    moving(7, 2);
    moving(2, 7);
    moving(1, 4);
    moving(6, 7);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
