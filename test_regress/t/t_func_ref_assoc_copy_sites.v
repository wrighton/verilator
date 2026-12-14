// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
// verilog_format: on

// Missing associative array elements passed to const ref arguments on more source lines than a
// word holds, each run twice, are warned of once for each line, also for the same line number of
// another file

module t;
  function automatic int peek(const ref int e);
    return e;
  endfunction
  function automatic int forward(const ref int aa[int]);
    int sum = 0;
    sum += peek(aa[0]);
    sum += peek(aa[1]);
    sum += peek(aa[2]);
    sum += peek(aa[3]);
    sum += peek(aa[4]);
    sum += peek(aa[5]);
    sum += peek(aa[6]);
    sum += peek(aa[7]);
    sum += peek(aa[8]);
    sum += peek(aa[9]);
    sum += peek(aa[10]);
    sum += peek(aa[11]);
    sum += peek(aa[12]);
    sum += peek(aa[13]);
    sum += peek(aa[14]);
    sum += peek(aa[15]);
    sum += peek(aa[16]);
    sum += peek(aa[17]);
    sum += peek(aa[18]);
    sum += peek(aa[19]);
    sum += peek(aa[20]);
    sum += peek(aa[21]);
    sum += peek(aa[22]);
    sum += peek(aa[23]);
    sum += peek(aa[24]);
    sum += peek(aa[25]);
    sum += peek(aa[26]);
    sum += peek(aa[27]);
    sum += peek(aa[28]);
    sum += peek(aa[29]);
    sum += peek(aa[30]);
    sum += peek(aa[31]);
    sum += peek(aa[32]);
    sum += peek(aa[33]);
    sum += peek(aa[34]);
    sum += peek(aa[35]);
    sum += peek(aa[36]);
    sum += peek(aa[37]);
    sum += peek(aa[38]);
    sum += peek(aa[39]);
    sum += peek(aa[40]);
    sum += peek(aa[41]);
    sum += peek(aa[42]);
    sum += peek(aa[43]);
    sum += peek(aa[44]);
    sum += peek(aa[45]);
    sum += peek(aa[46]);
    sum += peek(aa[47]);
    sum += peek(aa[48]);
    sum += peek(aa[49]);
    sum += peek(aa[50]);
    sum += peek(aa[51]);
    sum += peek(aa[52]);
    sum += peek(aa[53]);
    sum += peek(aa[54]);
    sum += peek(aa[55]);
    sum += peek(aa[56]);
    sum += peek(aa[57]);
    sum += peek(aa[58]);
    sum += peek(aa[59]);
    sum += peek(aa[60]);
    sum += peek(aa[61]);
    sum += peek(aa[62]);
    sum += peek(aa[63]);
    sum += peek(aa[64]);
    sum += peek(aa[65]);
    sum += peek(aa[66]);
    sum += peek(aa[67]);
    sum += peek(aa[68]);
    sum += peek(aa[69]);
    return sum;
  endfunction
`line 21 "t_func_ref_assoc_copy_other.v" 0
  function automatic int forward_other(const ref int aa[int]); return peek(aa[100]); endfunction
`line 96 "t/t_func_ref_assoc_copy_sites.v" 0
  int aa[int];
  initial begin
    repeat (2) if (forward(aa) + forward_other(aa) != 0) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
