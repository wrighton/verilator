// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_disp (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  /*verilator hier_block*/
  logic [7:0] q = 8'd0;
  always_ff @(posedge clk) begin
    q <= din;
    $write("sub_disp=%0d\n", din);
  end
  assign dout = q;
endmodule

module sub_foreign (
    input logic clk,
    output logic done
);
  /*verilator hier_block*/
  logic q = 1'b0;
  always_ff @(posedge clk) q <= ~q;
  initial
    forever begin
      @(posedge clk);
`ifdef VERILATOR
      $c(";");
`endif
    end
  assign done = q;
endmodule

module sub_fin (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  /*verilator hier_block*/
  logic [7:0] q = 8'd0;
  always_ff @(posedge clk) begin
    q <= din;
    if (din == 8'hff) $finish;
  end
  assign dout = q;
endmodule

module t;
  logic clk = 1'b0;
  logic done_for;
  logic [7:0] dout;
  logic [7:0] fin_din = 8'd1;
  logic [7:0] dout_fin;
  int pub_v  /*verilator public_flat_rw*/ = 0;

  sub_disp u_disp (
      .clk(clk),
      .din(8'd7),
      .dout(dout)
  );
  sub_fin u_fin (
      .clk(clk),
      .din(fin_din),
      .dout(dout_fin)
  );
  sub_foreign u_for (
      .clk(clk),
      .done(done_for)
  );

  // Post-#0 public variable access with NO post-#0 side effect:
  // sub_foreign (FOREIGN) must be pinned for VPI-public access, and sub_fin
  // (may call $finish) as the public write is observable once it finishes,
  // while sub_disp (SIDE_EFFECT only, not FOREIGN) must NOT be pinned.
  initial begin
    @(posedge clk);
    #0 pub_v = 1;
  end

  initial begin
    #1;
    clk = 1'b1;
    #1;
    `checkd(dout, 8'd7);
    `checkd(dout_fin, 8'd1);
    `checkd(pub_v, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
