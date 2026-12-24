// DESCRIPTION: Verilator: Verilog Test module
//
// Nonblocking assignments with a delay in automatic tasks inlined into class methods write after
// the call has ended. One whose index can be out of range writes through a temporary, which must
// still exist then (IEEE 1800-2023 10.4.2). The other variables are those of the call (6.21).
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef struct {
  int a;
  int b[4];
} s_t;

class Item;
  int x;
endclass

module t;
  bit clk = 0;
  int arr[5];
  int two[4][5];
  int evt[5];
  int nam[5];
  int cst[5];
  event go_ev;
  int frk[5];
  logic [69:0] bits;
  string str[5];
  s_t st[5];
  Item items[5];
  event ev[3];
  int hits[3];

  always #5 clk = !clk;

  for (genvar i = 0; i < 3; ++i) always @(ev[i]) hits[i]++;

  task automatic write(input int n);
    arr[n] <= #1 n * 3;
    two[n][n+1] <= #1 n;
    bits[n*8+:8] <= #1 8'(n + 1);
    str[n] <= #1 $sformatf("v%0d", n);
    st[n].b[n] <= #1 n;
    evt[n] <= @(posedge clk) n * 5;
    nam[n] <= @(go_ev) n * 6;
    cst[4] <= #1 9;
    ->> #1 ev[n];
  endtask

  task automatic write_fork(input int n);
    fork
      begin
        automatic int k = n;
        #1;
        frk[k] <= #1 k * 7;
      end
    join_none
  endtask

  // The handle is still the call's own
  task automatic write_item(input int n);
    Item it;
    it = items[n];
    #2;
    it.x <= #1 n;
  endtask

  class Cls;
    task go(int n);
      write(n);
      write_fork(n);
      write_item(n);
    endtask
    static task go_static(int n);
      arr[0] = 0;
      write(n);
    endtask
  endclass

  Cls c;

  initial begin
    c = new;
    foreach (items[i]) items[i] = new;
    fork
      c.go(1);
      c.go(2);
    join
    ->go_ev;
    #20;
    for (int i = 1; i < 3; ++i) begin
      `checkd(arr[i], i * 3);
      `checkd(two[i][i+1], i);
      `checkd(bits[i*8+:8], 8'(i + 1));
      `checkd(str[i] == $sformatf("v%0d", i), 1);
      `checkd(st[i].b[i], i);
      `checkd(evt[i], i * 5);
      `checkd(nam[i], i * 6);
      `checkd(frk[i], i * 7);
      `checkd(hits[i], 1);
      `checkd(items[i].x, i);
    end
    `checkd(cst[4], 9);
    nam[1] = 0;
    Cls::go_static(1);
    #2 ->go_ev;
    #20;
    `checkd(nam[1], 6);
    `checkd(arr[1], 3);
    `checkd(hits[1], 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
