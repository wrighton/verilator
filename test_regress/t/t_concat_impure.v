// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2025 Antmicro
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

int global_variable = 0;

function int side_effect;
  global_variable++;
  return 1;
endfunction

module t;
  reg [15:0] x;
  reg [15:0] y;
  initial begin
    {x, y} = side_effect() + 2;

    if (y != 3) $stop;
    if (x != 0) $stop;
    if (global_variable != 1) $stop;
  end

  // A destination with a side effect, as an index that calls a function, is assigned from one
  // read of its source, after the side effect (IEEE 1800-2023 10.4.1)
  logic [15:0] dest_source;
  logic [7:0] dest_bytes[3];
  logic [7:0] dest_pair[2];
  logic [7:0] dest_more[3];
  logic [7:0] dest_high;
  logic [7:0] dest_low;
  logic [7:0] dest_queue[$];
  int dest_calls = 0;
  function automatic int dest_index();
    ++dest_calls;
    dest_source = 16'h5678;
    return 1;
  endfunction
  function automatic int dest_other();
    ++dest_calls;
    dest_source = 16'h9abc;
    return 1;
  endfunction
  initial begin
    dest_source = 16'h1234;
    {dest_high, dest_bytes[dest_index()]} = dest_source;
    `checkh(dest_high, 8'h56);
    `checkh(dest_bytes[1], 8'h78);
    `checkh(dest_calls, 1);
    dest_source = 16'h1234;
    {{dest_high, dest_bytes[dest_index()]}, dest_low} = {dest_source, 8'h9a};
    `checkh(dest_high, 8'h56);
    `checkh(dest_bytes[1], 8'h78);
    `checkh(dest_low, 8'h9a);
    `checkh(dest_calls, 2);
    dest_source = 16'h1234;
    {dest_bytes[dest_index()], dest_more[dest_other()]} = dest_source;
    `checkh(dest_bytes[1], 8'h9a);
    `checkh(dest_more[1], 8'hbc);
    `checkh(dest_calls, 4);
    dest_source = 16'h1234;
    {>>{dest_high, dest_bytes[dest_index()]}} = dest_source;
    `checkh(dest_high, 8'h56);
    `checkh(dest_bytes[1], 8'h78);
    `checkh(dest_calls, 5);
    dest_source = 16'h1234;
    {dest_high, dest_bytes[dest_index()]} <= dest_source;
    #1;
    `checkh(dest_high, 8'h56);
    `checkh(dest_bytes[1], 8'h78);
    `checkh(dest_calls, 6);
    // Also of a nested stream, after an intra-assignment delay, which the value is read before
    // (IEEE 1800-2023 9.4.5)
    dest_low = 8'h00;
    {>>{{<<8{dest_pair[dest_index()], dest_high}}, dest_low}} = #1 24'h112233;
    `checkh(dest_pair[1], 8'h22);
    `checkh(dest_high, 8'h11);
    `checkh(dest_low, 8'h33);
    `checkh(dest_calls, 7);
    // Writing an element of a queue, which may insert it, is not such a side effect
    dest_queue = '{8'h00, 8'h00};
    {dest_queue[0], dest_queue[1]} = 16'h9abc;
    `checkh(dest_queue[0], 8'h9a);
    `checkh(dest_queue[1], 8'hbc);
    // A part outside its storage writes nothing, and the others are written (IEEE 1800-2023
    // 11.5.1)
    {dest_high, dest_bytes[dest_index()+2], dest_low} = 24'h445566;
    `checkh(dest_high, 8'h44);
    `checkh(dest_low, 8'h66);
    `checkh(dest_calls, 8);
  end

  initial begin
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
