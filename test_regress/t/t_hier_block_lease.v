// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ns

// Hierarchical block evaluated on pool workers, calling into C++ on every clock edge
module lane_child (
    input bit clk,
    input int unsigned id,
    input int unsigned din,
    output int unsigned q
);
  /*verilator hier_block*/
  import "DPI-C" function void observe_lane(
    input int unsigned id,
    input int unsigned din,
    input int unsigned oldq
  );
  initial q = 0;
  always @(posedge clk or negedge clk) begin
    observe_lane(id, din, q);
    q <= ((q ^ din) * 32'h0019660d) + id + 32'h3c6ef35f;
  end
endmodule

module t (
    input bit clk,
    input bit bad,
    input int unsigned data,
    output int unsigned lanes[0:23],
    output int unsigned rng_result
);
  import "DPI-C" function void observe_rng(
    input int tag,
    input string rs,
    input int unsigned draw
  );
  wire tap  /*verilator public_flat_rw*/  /*verilator forceable*/ = data[0];
  for (genvar i = 0; i < 24; ++i) begin : g
    lane_child child (
        .clk(clk),
        .id(i),
        .din((data ^ (32'h10203040 * i)) ^ {31'b0, tap}),
        .q(lanes[i])
    );
  end
  // Process-owned random state across a fork and timed resumption
  process p, childp;
  int unsigned r, cr;
  initial begin
    p = process::self();
    p.srandom(32'h18273645);
    observe_rng(0, p.get_randstate(), 0);
    r = $urandom;
    observe_rng(1, p.get_randstate(), r);
    fork
      begin
        childp = process::self();
        observe_rng(2, childp.get_randstate(), 0);
        cr = $urandom;
        observe_rng(3, childp.get_randstate(), cr);
        #2;
        observe_rng(4, childp.get_randstate(), cr);
        assert (childp == process::self())
        else $fatal(1, "wrong child");
        cr = $urandom;
        observe_rng(5, childp.get_randstate(), cr);
      end
    join_none
    // Forking may draw from the parent; continue from the state it leaves
    observe_rng(9, p.get_randstate(), r);
    #1;
    observe_rng(6, p.get_randstate(), r);
    assert (p == process::self() && p != childp)
    else $fatal(1, "wrong parent");
    r = $urandom;
    observe_rng(7, p.get_randstate(), r);
    wait fork;
    observe_rng(8, p.get_randstate(), r);
    rng_result = cr ^ r;
  end
  // An error below the error limit, then a fatal that must still stop
  always @(posedge bad)
    assert (!bad)
    else begin
      $error("LEASE_DIAG_FIRST");
      $fatal(1, "LEASE_DIAG_FATAL");
    end
endmodule
