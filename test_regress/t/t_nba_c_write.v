// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  import "DPI-C" context function void c_deposit(string name, int value);
  import "DPI-C" context function void c_force(string name, int value);
  import "DPI-C" context function void c_release(string name);
  import "DPI-C" function void c_scope_write(string name, int value);

  logic clk = 0;
  logic late = 0;
  logic rst_n = 1;
  logic en = 0;
  logic en_late = 0;

  int q_vpi  /*verilator public_flat_rw*/ = 1;
  int q_scope  /*verilator public_flat_rw*/ = 1;
  int q_part  /*verilator public_flat_rw*/ = 1;
  int q_two  /*verilator public_flat_rw*/ = 1;
  int q_rd  /*verilator public_flat_rd*/ = 1;
  int q_dollarc = 1;
  int q_force  /*verilator public_flat_rw*/  /*verilator forceable*/ = 1;
  // Not packed, and not written from C
  logic next = 0;
  int count = 0;
  real q_real  /*verilator public_flat_rw*/ = 1;
  struct {int m;} q_struct  /*verilator public_flat_rw*/ = '{1};

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) q_vpi <= 0;
    else if (en) q_vpi <= q_vpi + 7;
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) q_scope <= 0;
    else if (en) q_scope <= q_scope + 7;
  end
  always @(posedge clk or negedge rst_n) if (en) q_part[7:0] <= 8'h11;
  always @(posedge clk or negedge rst_n) if (en) q_rd <= 32'h11;
  always @(posedge clk or negedge rst_n) if (en) q_dollarc <= 32'h11;
  always @(posedge clk) if (en) q_two <= 32'h22;
  always @(posedge late) if (en_late) q_two <= 32'h33;
  always @(posedge clk or negedge rst_n) if (en) q_force <= 32'h44;
  always @(posedge clk) begin
    q_real <= 10.0 * count;
    q_struct.m <= 10 * count;
  end
  always @(posedge next) begin
    q_real <= 10.0 * count + 7.0;
    q_struct.m <= 10 * count + 7;
  end
  always @(posedge clk) begin
    #0;
    next = 1;
  end
  always @(negedge clk) begin
    // The later nonblocking assignment wins (IEEE 1800-2023 10.4.2)
    `checkh(int'(q_real), 10 * count + 7);
    `checkh(q_struct.m, 10 * count + 7);
    next = 0;
    ++count;
  end

  class Backdoor;
    // Write from C after the clocked blocks ran, but before their nonblocking assignments
    task write(int value);
      @(posedge clk);
      #0;
      c_deposit("q_vpi", value);
      c_scope_write("q_scope", value);
      c_deposit("q_part", value);
      c_deposit("q_two", value);
      c_scope_write("q_rd", value);
      $c(q_dollarc, " = ", value, ";");
    endtask
  endclass

  initial forever #5 clk = ~clk;

  initial begin
    automatic Backdoor backdoor = new;
    automatic int prev_vpi;
    automatic int prev_scope;
    for (int i = 0; i < 16; ++i) begin
      automatic int value = 32'h1000 + i;
      @(negedge clk);
      late = 0;
      en = i[0];
      en_late = i[1];
      prev_vpi = q_vpi;
      prev_scope = q_scope;
      backdoor.write(value);
      late = 1;  // The other clock of q_two rises in the same time step
      #1;
      // Only what a nonblocking assignment wrote replaces the value from C
      `checkh(q_vpi, en ? prev_vpi + 7 : value);
      `checkh(q_scope, en ? prev_scope + 7 : value);
      `checkh(q_part, en ? {value[31:8], 8'h11} : value);
      `checkh(q_rd, en ? 32'h11 : value);
      `checkh(q_dollarc, en ? 32'h11 : value);
      `checkh(q_two, en_late ? 32'h33 : en ? 32'h22 : value);
    end

    @(negedge clk);
    en = 0;
    @(posedge clk);
    #0 c_force("q_force", 32'h55);
    #1 `checkh(q_force, 32'h55);
    en = 1;
    @(posedge clk);
    #1 `checkh(q_force, 32'h55);
    en = 0;
    @(posedge clk);
    #0 c_release("q_force");
    #1 `checkh(q_force, 32'h55);  // Kept until assigned (IEEE 1800-2023 10.6.2)
    @(posedge clk);
    #0 c_deposit("q_force", 32'h66);
    #1 `checkh(q_force, 32'h66);
    en = 1;
    @(posedge clk);
    #1 `checkh(q_force, 32'h44);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
