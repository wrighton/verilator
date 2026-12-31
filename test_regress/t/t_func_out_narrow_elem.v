// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An element given to a narrower output or inout argument, at an index that may be out of range,
// of a task that also has another effect, so is still to run if no element is written

class Cls;
  int arr[3];
endclass

typedef struct {
  int other;
  int value;
} pair_t;

module t;

  logic [31:0] ten[10];
  int four[4];
  int two_dim[2][3];
  logic [2:0][31:0] packed_dim;
  pair_t pairs[3];
  Cls obj;
  int queue[$];
  int index;
  int calls;
  int result;

  task automatic get(output logic [7:0] value);
    ++calls;
    value = 8'hfe;
  endtask
  task automatic get_signed(output byte value);
    ++calls;
    value = -2;
  endtask
  task automatic add(inout byte value);
    ++calls;
    value += 1;
  endtask
  function automatic int add_ret(inout logic [3:0] value);
    ++calls;
    value += 1;
    return calls;
  endfunction

  initial begin
    foreach (ten[i]) ten[i] = 1000;
    foreach (four[i]) four[i] = 1000;
    foreach (two_dim[i, j]) two_dim[i][j] = 1000;
    packed_dim = '0;
    foreach (pairs[i]) pairs[i] = '{7, 1000};
    obj = new;
    foreach (obj.arr[i]) obj.arr[i] = 1000;

    // In range
    index = 1;
    get(ten[index]);
    `checkd(ten[1], 254);
    get_signed(four[index]);
    `checkd(four[1], -2);
    add(four[index]);
    `checkd(four[1], -1);
    add(two_dim[index][index + 1]);
    `checkd(two_dim[1][2], -23);  // 1000 is -24 as a byte
    get(packed_dim[index]);
    `checkd(packed_dim[1], 254);
    add(pairs[index].value);
    `checkd(pairs[1].value, -23);
    `checkd(pairs[1].other, 7);
    get_signed(obj.arr[index]);
    `checkd(obj.arr[1], -2);
    result = add_ret(four[index + 1]);
    `checkd(result, 8);
    `checkd(four[2], 9);  // 1000 is 8 in four bits
    queue = '{2, 0};
    add(ten[queue.pop_front()]);
    `checkd(ten[2], 32'hffff_ffe9);
    `checkd(queue.size(), 1);
    `checkd(calls, 9);

    // Out of range, so the task runs, but nothing is written
    index = 18;
    get(ten[index]);
    get_signed(four[index]);
    add(four[index]);
    add(two_dim[1][index]);
    add(two_dim[index][1]);
    get(packed_dim[index]);
    add(pairs[index].value);
    get_signed(obj.arr[index]);
    result = add_ret(four[index]);
    `checkd(result, 18);
    `checkd(calls, 18);
    foreach (ten[i]) `checkd(ten[i], i == 1 ? 254 : i == 2 ? 32'hffff_ffe9 : 1000);
    foreach (four[i]) `checkd(four[i], i == 1 ? -1 : i == 2 ? 9 : 1000);
    foreach (two_dim[i, j]) `checkd(two_dim[i][j], i == 1 && j == 2 ? -23 : 1000);
    `checkd(packed_dim, 96'h0000_0000_0000_00fe_0000_0000);
    foreach (pairs[i]) `checkd(pairs[i].value, i == 1 ? -23 : 1000);
    foreach (obj.arr[i]) `checkd(obj.arr[i], i == 1 ? -2 : 1000);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
