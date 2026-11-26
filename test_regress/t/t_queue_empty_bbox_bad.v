// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc (
  input logic c
);
  sequence s_ifc(x);
    @(posedge c) x == x;
  endsequence
endinterface

module t (
  input clk
);
  int q[$];
  logic b = 1;
  logic [1:0] vec = 0;

  ifc i (clk);

  property p_clocked(x);
    @(posedge clk) x == x;
  endproperty
  sequence s_clocked(x);
    @(posedge clk) x == x;
  endsequence
  property p_formal_clock(ck, x);
    @(posedge ck) disable iff (!b) x == x;
  endproperty
  property p_through(y);
    s_clocked(y);
  endproperty
  sequence s_formal_clock(ck, x);
    @(posedge ck) x == x;
  endsequence
  property p_chain(c, y);
    s_formal_clock(c, y);
  endproperty
  sequence s_default_clock(x, ck = clk);
    @(posedge ck) x == x;
  endsequence
  sequence s_default_formal(x, c2, ck = c2);
    @(posedge ck) x == x;
  endsequence
  sequence s_event(ev, x);
    @(ev) x == x;
  endsequence
  sequence s_vector_clock(ck, x);
    @(posedge ck[0]) x == x;
  endsequence
  property p_written(x);
    @(posedge clk) (1, x = 0) |-> ##1 x == 0;
  endproperty
  property p_queue_compare(x);
    @(posedge clk) x == q;
  endproperty
  property p_a(x);
    @(posedge clk) (x == x) and nexttime p_b(x);
  endproperty
  property p_b(x);
    @(posedge clk) (x == x) and nexttime p_a(x);
  endproperty
  sequence s_matched;
    @(posedge clk) s_clocked({}).matched;
  endsequence

  // Illegal, as an empty queue has no target here (IEEE 1800-2023 10.10): one error each, also
  // with --bbox-unsup, which does not disable it
  assert property (p_clocked({}));
  assert property (s_clocked({}));
  assert property (p_formal_clock(clk, {}));
  assert property (p_through({}));
  assert property (p_chain(clk, {}));
  assert property (s_default_clock({}));
  assert property (s_default_formal({}, clk));
  assert property (@(posedge clk) b |-> s_clocked({}));
  assert property (s_event(posedge clk, {}));
  assert property (s_vector_clock(vec, {}));
  assert property (i.s_ifc({}));
  assert property (p_written({}));
  assert property (p_queue_compare({}));
  assert property (p_a({}));
  assert property (s_matched);
  assert property (@(posedge clk) disable iff (s_clocked({}).triggered) 1);
  always @(posedge clk) if (s_clocked({}).triggered) $display("triggered");
  initial @(s_clocked({})) $display("event");

  // Formals that need their types only as written, a select, a clock, or a typed formal's actual
  property p_written_only(x);
    @(posedge clk) (1, x = 0) |-> 1;
  endproperty
  sequence s_select(x);
    @(posedge clk) x[0];
  endsequence
  sequence s_clock_only(ck, x);
    @(posedge ck) 1;
  endsequence
  sequence s_typed_int(int w = 0, int z);
    @(posedge clk) z == w;
  endsequence
  sequence s_to_typed(y);
    s_typed_int(.z(y));
  endsequence
  sequence s_typed_unused(int z);
    @(posedge clk) 1;
  endsequence
  sequence s_to_typed_unused(y);
    s_typed_unused(y);
  endsequence
  assert property (p_written_only({}));
  assert property (s_select({}));
  assert property (s_clock_only({}, 1));
  assert property (s_to_typed({}));
  assert property (s_to_typed_unused({}));

  // Referenced only as a boolean or a sequence, so replaced by '{}' (IEEE 1800-2023 F.4.1)
  sequence s_bool_delay(x, y);
    @(posedge clk) x == x ##1 y;
  endsequence
  sequence s_bool_and(x, y);
    @(posedge clk) x == x && y;
  endsequence
  property p_bool_impl(x, y);
    @(posedge clk) x == x and (y |-> 1'b1);
  endproperty
  property p_bool_disable(x, y);
    @(posedge clk) disable iff (y) x == x;
  endproperty
  sequence s_seq_first_match(x, y);
    @(posedge clk) x == x ##0 first_match(y);
  endsequence
  sequence s_seq_throughout(x, y);
    @(posedge clk) x == x ##0 (y throughout (1 ##1 1));
  endsequence
  sequence s_seq_repeat(x, y);
    @(posedge clk) x == x ##0 y[*2];
  endsequence
  sequence s_bool_only(z);
    @(posedge clk) z;
  endsequence
  sequence s_bool_given_on(x, y);
    @(posedge clk) x == x ##0 s_bool_only(y);
  endsequence
  assert property (s_bool_delay(1, {}));
  assert property (s_bool_and(1, {}));
  assert property (p_bool_impl(1, {}));
  assert property (p_bool_disable(1, {}));
  assert property (s_seq_first_match(1, {}));
  assert property (s_seq_throughout(1, {}));
  assert property (s_seq_repeat(1, {}));
  assert property (s_bool_given_on(1, {}));

  // Mutually recursive, with the instance given '{}' after one of the other (IEEE 1800-2023
  // 16.12.17), so its formal is found referenced through the other's
  property p_recursive(x);
    @(posedge clk) 1'b1 |=> q_recursive(x);
  endproperty
  property q_recursive(y);
    @(posedge clk) (1'b1 |=> p_recursive(y)) or (y == y);
  endproperty
  assert property (q_recursive(1));
  assert property (p_recursive({}));

  // Within, not the whole of, the actual argument of an unused formal, so referenced
  sequence s_unused_z(z);
    @(posedge clk) 1;
  endsequence
  sequence s_in_select(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y[0]);
  endsequence
  sequence s_in_not(x, y);
    @(posedge clk) x == x ##0 s_unused_z(!y);
  endsequence
  sequence s_in_eq(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y == y);
  endsequence
  sequence s_in_add(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y + 1);
  endsequence
  sequence s_in_past(x, y);
    @(posedge clk) x == x ##0 s_unused_z($past(y));
  endsequence
  sequence s_in_size(x, y);
    @(posedge clk) x == x ##0 s_unused_z(y.size());
  endsequence
  assert property (s_in_select(1, {}));
  assert property (s_in_not(1, {}));
  assert property (s_in_eq(1, {}));
  assert property (s_in_add(1, {}));
  assert property (s_in_past(1, {}));
  assert property (s_in_size(1, {}));
endmodule
