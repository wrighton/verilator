// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Readers of an input port below a forced port, each into a net with another, tristate driver,
// or comparing its drive state
// verilator lint_off MULTIDRIVEN
module r_lit (
    input wire [6:0] d,
    input bit off
);
  wire [6:0] m;
  assign m = d;
  assign m = off ? 7'h00 : 'z;
endmodule

module r_bufif (
    input wire [6:0] d,
    input bit off
);
  wire [6:0] m;
  assign m = d;
  bufif1 b[6:0] (m, 7'h00, {7{off}});
endmodule

module r_strength (
    input wire [6:0] d,
    input bit off
);
  wire [6:0] m;
  assign m = d;
  assign (strong0, highz1) m = {7{!off}};
endmodule

module r_indirect (
    input wire [6:0] d,
    input bit off
);
  wire [6:0] s = off ? 7'h00 : 'z;
  wire [6:0] m;
  assign m = d;
  assign m = s;
endmodule

module r_pass (
    input wire [6:0] a,
    output wire [6:0] z
);
  assign z = a;
endmodule

module r_output (
    input wire [6:0] d,
    input bit off
);
  wire [6:0] mid;
  wire [6:0] m;
  r_pass u (
      d,
      mid
  );
  assign m = mid;
  assign m = off ? 7'h00 : 'z;
endmodule

module r_pull (
    input wire [6:0] d
);
  wire [6:0] m;
  assign m = d;
  pullup pu[6:0] (m);
endmodule

module r_tri1 (
    input wire [6:0] d
);
  tri1 [6:0] m;
  assign m = d;
endmodule
// verilator lint_on MULTIDRIVEN

module r_inout_port (
    inout wire [6:0] e
);
endmodule

module r_inout (
    input wire [6:0] d
);
  wire [6:0] m = d;
  r_inout_port u (m);
endmodule

module r_caseeq (
    input wire [6:0] d
);
  wire [6:0] m = {6'h00, !(d === 'z)};
endmodule

module r_countz (
    input wire [6:0] d
);
  wire [6:0] m = 7'($countbits(d, 1'bz));
endmodule

module r_caseeq_out (
    input wire [6:0] d,
    output wire q
);
  assign q = !(d === 'z);
endmodule

localparam int KINDS = 11;
localparam int CASEEQ = 8;
localparam int COUNTZ = 9;

// The reader of kind KIND
module readers #(
    parameter int KIND = 0
) (
    input wire [6:0] d,
    input bit off
);
  if (KIND == 0) begin : g_r
    r_lit r (
        d,
        off
    );
  end
  else if (KIND == 1) begin : g_r
    r_bufif r (
        d,
        off
    );
  end
  else if (KIND == 2) begin : g_r
    r_strength r (
        d,
        off
    );
  end
  else if (KIND == 3) begin : g_r
    r_indirect r (
        d,
        off
    );
  end
  else if (KIND == 4) begin : g_r
    r_output r (
        d,
        off
    );
  end
  else if (KIND == 5) begin : g_r
    r_pull r (d);
  end
  else if (KIND == 6) begin : g_r
    r_tri1 r (d);
  end
  else if (KIND == 7) begin : g_r
    r_inout r (d);
  end
  else if (KIND == 8) begin : g_r
    r_caseeq r (d);
  end
  else if (KIND == 9) begin : g_r
    r_countz r (d);
  end
  else begin : g_r
    wire q;
    r_caseeq_out r (
        d,
        q
    );
  end
endmodule

// Passes the port down to a reader
module relay #(
    parameter int KIND = 0
) (
    input wire [6:0] d,
    input bit off
);
  readers #(KIND) rs (
      d,
      off
  );
endmodule

// Forced to a tristate net a clocking block drives, read two instances below
module leaf_net #(
    parameter int KIND = 0
) (
    input wire [6:0] p,
    input bit clk,
    input bit off
);
  logic [6:0] sample;
  wire [6:0] rhs = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
  relay #(KIND) y (
      p,
      off
  );
  initial begin
    #1 cb.sample <= 7'h2a;
    #1 force p = rhs;
    #2 release p;
  end
endmodule

// Forced to a net of z bits
module leaf_z #(
    parameter int KIND = 0
) (
    input wire [6:0] p,
    input bit off
);
  wire [6:0] rhs = 'z;
  readers #(KIND) rs (
      p,
      off
  );
  initial begin
    #2 force p = rhs;
    #2 release p;
  end
endmodule

module src (
    input bit clk
);
  logic [6:0] v;
  clocking cb @(posedge clk);
    output v;
  endclocking
endmodule

// Forced through a hierarchical reference, by a force that does not run
module leaf_xref #(
    parameter int KIND = 0
) (
    input wire [6:0] p,
    input bit clk,
    input bit go,
    input bit off
);
  src s (clk);
  readers #(KIND) rs (
      p,
      off
  );
  initial #2 if (go) force p = s.v;
endmodule

module t;
  bit clk;
  bit off;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h11;
  for (genvar k = 0; k < KINDS; ++k) begin : g_kind
    // A case equality reads one, the nets the driven value
    localparam logic [6:0] UNFORCED = k == CASEEQ ? 7'h01 : 7'h11;
    localparam logic [6:0] FORCED = k == CASEEQ ? 7'h01 : 7'h2a;
    wire [6:0] nn = raw;
    wire [6:0] nx = raw;
    wire [6:0] nz = raw;
    leaf_net #(k) ln (
        nn,
        clk,
        off
    );
    leaf_xref #(k) lx (
        nx,
        clk,
        1'b0,
        off
    );
    leaf_z #(k) lz (
        nz,
        off
    );
    if (k == COUNTZ) begin : g_count
      // Counts the z bits of the forced z value
      initial begin
        #3.2;
        `checkh(lz.rs.g_r.r.m, 7'd7);
      end
    end
    else if (k < KINDS - 1) begin : g_net
      initial begin
        #1.2;
        `checkh(ln.y.rs.g_r.r.m, UNFORCED);
        `checkh(lx.rs.g_r.r.m, UNFORCED);
        `checkh(lz.rs.g_r.r.m, UNFORCED);
        #2;
        `checkh(ln.y.rs.g_r.r.m, FORCED);
        `checkh(lx.rs.g_r.r.m, UNFORCED);
        #2;
        `checkh(ln.y.rs.g_r.r.m, UNFORCED);
        `checkh(lx.rs.g_r.r.m, UNFORCED);
        `checkh(lz.rs.g_r.r.m, UNFORCED);
      end
    end
    else begin : g_out
      initial begin
        #1.2;
        `checkh(ln.y.rs.g_r.q, 1'b1);
        `checkh(lx.rs.g_r.q, 1'b1);
        `checkh(lz.rs.g_r.q, 1'b1);
        #2;
        `checkh(ln.y.rs.g_r.q, 1'b1);
        `checkh(lx.rs.g_r.q, 1'b1);
        // A case equality gives a driven result, never z
        `checkh(lz.rs.g_r.q === 1'bz, 1'b0);
        #2;
        `checkh(ln.y.rs.g_r.q, 1'b1);
        `checkh(lx.rs.g_r.q, 1'b1);
        `checkh(lz.rs.g_r.q, 1'b1);
      end
    end
  end
  initial begin
    #6;
    off = 1'b1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
