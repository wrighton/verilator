// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface arr_ifc;
  logic x;
endinterface

interface vblk_ifc;
  logic x;
  logic y;
endinterface

interface vblk2_ifc;
  logic y;
endinterface

interface task_ifc;
  logic x;
endinterface

interface sel_ifc;
  logic x;
endinterface

class TaskDrv;
  virtual task_ifc vif;
  task put(logic d);
    vif.x <= d;
  endtask
endclass

module t (
    input clk,
    input logic [7:0] a,
    input logic b,
    input logic sel,
    output logic [7:0] y,
    output logic v,
    output logic q,
    output logic z
);

  // An 'always @*' blocking write of a variable it also reads, and a nonblocking assignment to
  // that variable
  logic [7:0] tmp;
  always @* begin
    tmp = a + 8'd1;
    y = tmp;
  end
  always @(posedge clk) tmp <= 8'h80;

  // An 'always @*' blocking write, and a nonblocking assignment
  always @* v = ~b;
  always @(posedge clk) v <= a[0];

  // A nonblocking assignment through an element of a virtual interface array selected at run
  // time
  arr_ifc arr_i[2] ();
  virtual arr_ifc vifs[2];
  initial begin
    vifs[0] = arr_i[0];
    vifs[1] = arr_i[1];
  end
  always @(posedge clk) vifs[sel].x <= a[3];
  always @(b) arr_i[0].x = b;

  // A blocking write through a virtual interface, and nonblocking assignments
  vblk_ifc vblk_i ();
  virtual vblk_ifc vblk_vif = vblk_i;
  always @(b) vblk_vif.y = b;
  always @(posedge clk) vblk_i.y <= a[4];
  always @(posedge clk) vblk_vif.x <= a[5];

  // The same, with also a direct blocking write the procedure makes, of an interface of its own
  vblk2_ifc vblk2_i ();
  virtual vblk2_ifc vblk2_vif = vblk2_i;
  always @(b) begin
    vblk2_vif.y = b;
    z = b;
  end
  always @(posedge clk) vblk2_i.y <= a[4];
  always @(posedge clk) z <= a[5];

  // A blocking write of an element, and a nonblocking assignment at a run-time index, which
  // may update it
  logic arr2[2];
  always @(b) arr2[1] = b;
  always @(posedge clk) arr2[sel] <= a[6];

  // A blocking write through a handle, and a nonblocking assignment to the handle
  sel_ifc sel0_i ();
  sel_ifc sel1_i ();
  virtual sel_ifc sel_vif = sel0_i;
  always @(posedge clk) sel_vif <= sel ? sel1_i : sel0_i;
  always @(b) sel_vif.x = b;

  // A nonblocking assignment in a task an 'always_ff' calls, which another process may write
  // (IEEE 1800-2023 9.2.2.2), also when the task is a method writing through a virtual interface
  task automatic put_q(logic d);
    q <= d;
  endtask
  always_ff @(posedge clk) put_q(a[6]);
  always @(b) q = b;
  task_ifc task_i ();
  TaskDrv task_d;
  initial begin
    task_d = new;
    task_d.vif = task_i;
  end
  always_ff @(posedge clk) task_d.put(a[7]);
  always @(b) task_i.x = b;

endmodule
