// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Libraries whose sampled values only clocked logic reads, or that sample nothing, whose
// combinational update may skip an evaluation with unchanged inputs. Each real output keeps the
// caller from reusing the results of the combinational update.

// The actions of a concurrent assertion reading sampled values
module sub_dguard_assert (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  int hits = 0;
  int fails = 0;
  assign rout = real'(din);
  assert property (@(posedge clk) $rose(din[0]) |-> ##1 din[0] || 1'b1) hits++;
  else fails++;
  assign dout = hits ^ (fails << 16) ^ {24'd0, din};
endmodule

// The action of a cover reading sampled values
module sub_dguard_cover (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  int hits = 0;
  assign rout = real'(din);
  cover property (@(posedge clk) $stable(din) ##1 $changed(din)) hits++;
  assign dout = hits ^ {24'd0, din};
endmodule

// Sampled value functions in a clocked process
module sub_dguard_past (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] o = 0;
  assign rout = real'(din);
  always @(posedge clk) o <= $past(din, 2) ^ {7'd0, $fell(din[1])};
  assign dout = {24'd0, o} ^ {24'd0, din};
endmodule

// An assertion of sampled values that elaboration removes, so nothing is sampled
module sub_dguard_unsampled (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  localparam bit EN = 0;
  logic [31:0] r = 0;
  assign rout = real'(din);
  always @(posedge clk) begin
    r <= r + {24'd0, din};
    if (EN) assert ($past(din) != 8'hff);
  end
  assign dout = r ^ {24'd0, din};
endmodule

// A deferred assertion in a clocked process, whose event only starts its reports
module sub_dguard_defer (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [31:0] r = 0;
  assign rout = real'(din);
  always @(posedge clk) begin
    r <= r + {24'd0, din};
    assert #0 (din != 8'hff);
  end
  assign dout = r ^ {24'd0, din};
endmodule

// Libraries whose combinational update is not guarded: input logic reading a sampled value,
// which each evaluation samples again, a deferred assertion in input logic, and a deferred
// assertion whose action writes a variable, whose event does more than start reports

module sub_snoguard_ico (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [7:0] r = 0;
  assign rout = real'(din);
  always_ff @(posedge clk) r <= din;
  assign dout = {24'd0, $sampled(r)} ^ {24'd0, din};
endmodule

module sub_snoguard_comb_defer (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [31:0] r = 0;
  assign rout = real'(din);
  always_ff @(posedge clk) r <= r + {24'd0, din};
  always_comb assert #0 (din != 8'hff);
  assign dout = r ^ {24'd0, din};
endmodule

module sub_snoguard_defer_action (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout,
    output real rout
);
  /*verilator hier_block*/
  logic [31:0] r = 0;
  int fails = 0;
  function automatic void bump();
    fails++;
  endfunction
  assign rout = real'(din);
  always @(posedge clk) begin
    r <= r + {24'd0, din};
    assert #0 (din != 8'hff)
    else bump();
  end
  assign dout = r ^ {24'd0, din} ^ fails;
endmodule

module t (
    input clk
);
  int cyc = 0;
  logic [7:0] din = 0;
  logic [31:0] assert_out, cover_out, past_out, unsampled_out, defer_out;
  logic [31:0] ico_out, comb_defer_out, defer_action_out;
  real rout[8];

  sub_dguard_assert u_assert (
      .clk(clk),
      .din(din),
      .dout(assert_out),
      .rout(rout[0])
  );
  sub_dguard_cover u_cover (
      .clk(clk),
      .din(din),
      .dout(cover_out),
      .rout(rout[1])
  );
  sub_dguard_past u_past (
      .clk(clk),
      .din(din),
      .dout(past_out),
      .rout(rout[2])
  );
  sub_dguard_unsampled u_unsampled (
      .clk(clk),
      .din(din),
      .dout(unsampled_out),
      .rout(rout[3])
  );
  sub_dguard_defer u_defer (
      .clk(clk),
      .din(din),
      .dout(defer_out),
      .rout(rout[4])
  );
  sub_snoguard_ico u_ico (
      .clk(clk),
      .din(din),
      .dout(ico_out),
      .rout(rout[5])
  );
  sub_snoguard_comb_defer u_comb_defer (
      .clk(clk),
      .din(din),
      .dout(comb_defer_out),
      .rout(rout[6])
  );
  sub_snoguard_defer_action u_defer_action (
      .clk(clk),
      .din(din),
      .dout(defer_action_out),
      .rout(rout[7])
  );

  // This model suspends too, so that its build links the timing runtime the libraries need
  initial @(posedge clk);

  // Reference copies of the libraries' logic
  int a_hits = 0;
  int a_fails = 0;
  assert property (@(posedge clk) $rose(din[0]) |-> ##1 din[0] || 1'b1) a_hits++;
  else a_fails++;
  int c_hits = 0;
  cover property (@(posedge clk) $stable(din) ##1 $changed(din)) c_hits++;
  logic [7:0] p_o = 0;
  always @(posedge clk) p_o <= $past(din, 2) ^ {7'd0, $fell(din[1])};
  logic [31:0] r = 0;
  always @(posedge clk) r <= r + {24'd0, din};

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  // Hold the input for several cycles, so that evaluations repeat with unchanged inputs. It
  // changes between the clock edges, so that the libraries sample what the reference does.
  always @(negedge clk) if (cyc % 4 == 0) din <= din + 8'd29;

  always @(negedge clk) begin
    `checkh(assert_out, a_hits ^ (a_fails << 16) ^ {24'd0, din});
    `checkh(cover_out, c_hits ^ {24'd0, din});
    if (cyc > 4) `checkh(past_out, {24'd0, p_o} ^ {24'd0, din});
    `checkh(unsampled_out, r ^ {24'd0, din});
    `checkh(defer_out, r ^ {24'd0, din});
    `checkh(comb_defer_out, r ^ {24'd0, din});
    `checkh(defer_action_out, r ^ {24'd0, din});
  end
endmodule
