// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pattern_types;
  typedef struct packed {
    logic signed [6:0] high;
    logic low;
  } pair_t;
  typedef struct packed {
    bit [6:0] high;
    bit low;
  } bits_t;
  typedef struct packed signed {
    logic [6:0] high;
    logic low;
  } signed_pair_t;
  typedef struct packed {
    logic [3:0] high;
    logic [3:0] low;
  } halves_t;
  typedef logic [4:0] five_t;
  typedef logic [2:0] three_t;
  typedef struct packed {
    five_t high;
    three_t low;
  } split_t;
endpackage

interface pattern_driver #(
    parameter int DW = 8
) (
    output wire [DW-1:0] p,
    input wire [DW-1:0] value
);
  assign p = value;
endinterface

// A bound output driver is outside the target's code; no ASSIGNIN suppression is needed.
module pattern_sink #(
    parameter type T = pattern_types::pair_t
) (
    input wire [$bits(T)-1:0] p,
    input wire [$bits(T)-1:0] value
);
endmodule
bind pattern_sink pattern_driver #($bits(
    T
)) driver (
    .p(p),
    .value(value)
);

// A named pattern is a forward value, not a destination (IEEE 1800-2023 10.9).
module named_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind named_pattern_sink pattern_driver driver (
    .p(p),
    .value(value)
);

// Separate formals for a type-keyed pattern, its positional equivalent and a select by a wide
// constant index, so each is observed independently
module typed_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind typed_pattern_sink pattern_driver driver (
    .p(p),
    .value(value)
);
module typed_control_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind typed_control_sink pattern_driver driver (
    .p(p),
    .value(value)
);
module wide_index_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind wide_index_pattern_sink pattern_driver driver (
    .p(p),
    .value(value)
);
module count_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind count_pattern_sink pattern_driver driver (
    .p(p),
    .value(value)
);

// The same declaration has a net destination and a variable value; only the net returns.
module mixed_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind mixed_sink pattern_driver driver (
    .p(p),
    .value(value)
);

module resolved_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value,
    output wire [7:0] observed
);
  assign observed = p;
endmodule
bind resolved_pattern_sink pattern_driver driver (
    .p(p),
    .value(value)
);

module late_alias_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind late_alias_sink pattern_driver driver (
    .p(p),
    .value(value)
);

module read_sink (
    input wire [7:0] p,
    output wire [7:0] seen
);
  assign seen = p;
endmodule

module bit_pair_read_sink (
    input wire [1:0] p,
    output wire [1:0] seen
);
  assign seen = p;
endmodule

module pattern_cases (
    output bit done
);
  import pattern_types::*;
  logic [7:0] value;
  wire [6:0] nh;
  wire nl;
  wire [6:0] ph;
  wire pl;
  wire [15:0] selected;
  named_pattern_sink named (
      .p(pair_t'{low: nl, high: nh}),
      .value(value)
  );
  // A type-keyed pattern is a value too, although its positional equivalent, with the same
  // distinct destinations, is coerced
  wire [4:0] typed_high;
  wire [2:0] typed_low;
  wire [4:0] control_high;
  wire [2:0] control_low;
  typed_pattern_sink typed (
      .p(split_t'{five_t: typed_high, three_t: typed_low}),
      .value(value)
  );
  typed_control_sink typed_control (
      .p(split_t'{control_high, control_low}),
      .value(value)
  );
  // The width of an indexed part-select is a constant expression, also when it calls a
  // function, so the member is a destination
  function automatic int one();
    return 1;
  endfunction
  wire [7:0] counted;
  count_pattern_sink counted_member (
      .p(pair_t'{counted[7:1], counted[0+:one()]}),
      .value(value)
  );
  // An in-range index wider than 32 bits selects its exact bit
  wire [15:0] wide_selected;
  // verilator lint_off WIDTH
  wide_index_pattern_sink wide_index (
      .p(pair_t'{wide_selected[14:8], wide_selected[65'd0]}),
      .value(value)
  );
  // verilator lint_on WIDTH
  pattern_sink positional (
      .p(pair_t'{ph, pl}),
      .value(value)
  );
  // A pattern of a signed type returns too
  wire [6:0] sh;
  wire sl;
  pattern_sink #(
      .T(signed_pair_t)
  ) signed_positional (
      .p(signed_pair_t'{sh, sl}),
      .value(value)
  );
  pattern_sink select_net (
      // A narrow constant index selects its exact bit, so it is a destination too
      .p(pair_t'{selected[14:8], selected[4'd0]}),
      .value(value)
  );

  wire [6:0] mh;
  wire ml;
  logic [6:0] variable_h;
  logic variable_l;
  mixed_sink mixed_net (
      .p(pair_t'{mh, ml}),
      .value(value)
  );
  mixed_sink mixed_var (
      .p(pair_t'{variable_h, variable_l}),
      .value(value)
  );

  // The positional pin has an existing driver. The named pin on the same formal
  // still supplies only a value, even while the positional pin returns a drive.
  logic resolved_ext_en;
  wire [6:0] resolved_high = resolved_ext_en ? value[7:1] : 7'bzzzzzzz;
  wire resolved_low = resolved_ext_en ? value[0] : 1'bz;
  wire [6:0] resolved_named_high;
  wire resolved_named_low;
  wire [7:0] resolved_pos_seen, resolved_named_seen;
  resolved_pattern_sink resolved_pos (
      .p(pair_t'{resolved_high, resolved_low}),
      .value(value),
      .observed(resolved_pos_seen)
  );
  resolved_pattern_sink resolved_named (
      .p(pair_t'{high: resolved_named_high, low: resolved_named_low}),
      .value(value),
      .observed(resolved_named_seen)
  );

  logic [3:0] alias_raw;
  wire [3:0] alias_high;
  wire [3:0] alias_low;
  assign alias_high = alias_raw;
  late_alias_sink aliased (
      .p(halves_t'{alias_high, alias_low}),
      .value(value)
  );
  // Deliberately after the pattern: its proof must recheck the full alias inventory.
  alias alias_high = alias_low;

  // These are valid forward values, not writable inverse mappings.
  logic [6:0] a;
  logic b;
  logic [14:0] wider;
  wire [7:0] seen_named, seen_default, seen_constant, seen_cast, seen_func, seen_duplicate;
  function automatic logic [6:0] invert(input logic [6:0] x);
    return ~x;
  endfunction
  read_sink rn (
      .p(pair_t'{low: b, high: a}),
      .seen(seen_named)
  );
  read_sink rd (
      .p(pair_t'{high: a, default: 1'b1}),
      .seen(seen_default)
  );
  read_sink rc (
      .p(pair_t'{high: 7'h24, low: 1'b0}),
      .seen(seen_constant)
  );
  read_sink rt (
      .p(pair_t'{high: 7'(wider), low: b}),
      .seen(seen_cast)
  );
  read_sink rf (
      .p(pair_t'{high: invert(a), low: b}),
      .seen(seen_func)
  );
  read_sink rr (
      .p(pair_t'{high: {7{b}}, low: b}),
      .seen(seen_duplicate)
  );

  typedef struct packed {
    logic high;
    logic low;
  } bit_pair_t;
  logic [3:0] index_data;
  logic index_peer_value;
  int index_value;
  wire [3:0] index_net = index_data;
  wire index_peer = index_peer_value;
  wire [1:0] index_seen;
  function automatic int select_index(input int i);
    return i;
  endfunction
  bit_pair_read_sink runtime_select (
      .p(bit_pair_t'{index_net[select_index(index_value)], index_peer}),
      .seen(index_seen)
  );

  initial begin
    index_data = 4'b1010;
    index_peer_value = 1'b1;
    index_value = 0;
    resolved_ext_en = 0;
    value = 8'hb3;
    alias_raw = 4'h0;
    variable_h = 7'h12;
    variable_l = 0;
    a = 7'h53;
    b = 1;
    wider = 15'h1234;
    #1;
    `checkh(nh, 7'bzzzzzzz);
    `checkh(nl, 1'bz);
    `checkh(typed_high, 5'bzzzzz);
    `checkh(typed_low, 3'bzzz);
    `checkh({control_high, control_low}, value);
    `checkh({wide_selected[14:8], wide_selected[0]}, value);
    `checkh(counted, value);
    `checkh({ph, pl}, value);
    `checkh({sh, sl}, value);
    `checkh({selected[14:8], selected[0]}, value);
    `checkh(variable_h, 7'h12);
    `checkh(variable_l, 0);
    // A proved positional net destination still returns on this input formal.
    `checkh({mh, ml}, value);
    `checkh(seen_named, {a, b});
    `checkh(seen_default, {a, 1'b1});
    `checkh(seen_constant, 8'h48);
    `checkh(seen_cast, {wider[6:0], b});
    `checkh(seen_func, {7'h2c, b});
    `checkh(seen_duplicate, 8'hff);
    `checkh(alias_high, alias_raw);
    `checkh(alias_low, alias_raw);
    `checkh(index_seen, 2'b01);
    `checkh({resolved_high, resolved_low}, value);
    `checkh(resolved_pos_seen, value);
    `checkh(resolved_named_seen, value);
    `checkh(resolved_named_high, 7'bzzzzzzz);
    `checkh(resolved_named_low, 1'bz);
    resolved_ext_en = 1;
    index_peer_value = 1'b0;
    index_value = 1;
    value = 8'h64;
    alias_raw = 4'h9;
    a = 7'h12;
    b = 0;
    wider = 15'h1265;
    #1;
    `checkh(nh, 7'bzzzzzzz);
    `checkh(nl, 1'bz);
    `checkh(typed_high, 5'bzzzzz);
    `checkh(typed_low, 3'bzzz);
    `checkh({control_high, control_low}, value);
    `checkh({wide_selected[14:8], wide_selected[0]}, value);
    `checkh(counted, value);
    `checkh({ph, pl}, value);
    `checkh({sh, sl}, value);
    `checkh({selected[14:8], selected[0]}, value);
    // A proved positional net destination still returns on this input formal.
    `checkh({mh, ml}, value);
    `checkh(variable_h, 7'h12);
    `checkh(variable_l, 0);
    `checkh(seen_named, {a, b});
    `checkh(seen_default, {a, 1'b1});
    `checkh(seen_cast, {wider[6:0], b});
    `checkh(seen_func, {7'h6d, b});
    `checkh(seen_duplicate, 8'h00);
    `checkh(index_seen, 2'b10);
    `checkh({resolved_high, resolved_low}, value);
    `checkh(resolved_pos_seen, value);
    `checkh(resolved_named_seen, value);
    `checkh(resolved_named_high, 7'bzzzzzzz);
    `checkh(resolved_named_low, 1'bz);
    `checkh(alias_high, alias_raw);
    `checkh(alias_low, alias_raw);
    done = 1;
  end
endmodule

package bound_pattern_types;
  typedef struct packed {
    logic [6:0] tag;
    logic last;
  } payload_t;
  typedef struct packed {
    bit [6:0] tag;
    bit last;
  } bit_payload_t;
  typedef struct packed {
    logic high;
    logic low;
  } two_bits_t;
endpackage

interface bound_pattern_driver #(
    parameter int DW = 8
) (
    output wire [DW-1:0] data,
    input wire [DW-1:0] value
);
  assign data = value;
endinterface
interface bound_pattern_rv #(
    parameter type T = bound_pattern_types::payload_t
) (
    input wire [$bits(T)-1:0] data,
    input wire [$bits(T)-1:0] value
);
endinterface
bind bound_pattern_rv bound_pattern_driver #($bits(
    T
)) driver (
    .data(data),
    .value(value)
);

interface bound_pattern_harness (
    input wire [6:0] tag,
    input wire last,
    input wire [7:0] value
);
  bound_pattern_rv tx (
      .data(bound_pattern_types::payload_t'{tag, last}),
      .value(value)
  );
endinterface
module bound_pattern_dut (
    input wire [6:0] tag,
    input wire last,
    input wire [7:0] value,
    output wire [7:0] seen
);
  assign seen = {tag, last};
  bound_pattern_harness h (
      .tag(tag),
      .last(last),
      .value(value)
  );
endmodule

// Repeated NET bits and a two-state constructor are legal values but not typed NET bijections.
module duplicate_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind duplicate_pattern_sink bound_pattern_driver driver (
    .data(p),
    .value(value)
);
module bit_loss_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind bit_loss_pattern_sink bound_pattern_driver driver (
    .data(p),
    .value(value)
);
module negative_index_sink (
    input wire [1:0] p,
    input wire [1:0] value
);
endmodule
bind negative_index_sink bound_pattern_driver #(2) driver (
    .data(p),
    .value(value)
);

module wrapped_index_sink (
    input wire [1:0] p,
    input wire [1:0] value
);
endmodule
bind wrapped_index_sink bound_pattern_driver #(2) driver (
    .data(p),
    .value(value)
);

module negative_lsb_sink (
    input wire [1:0] p,
    input wire [1:0] value
);
endmodule
bind negative_lsb_sink bound_pattern_driver #(2) driver (
    .data(p),
    .value(value)
);

interface pattern_leaf_if;
  wire [6:0] tag;
endinterface
module xref_pattern_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind xref_pattern_sink bound_pattern_driver driver (
    .data(p),
    .value(value)
);
module pattern_views (
    pattern_leaf_if left,
    pattern_leaf_if right,
    input wire [7:0] value
);
  // Two interface port spellings resolve to the same NET in the owning instance.
  xref_pattern_sink sink (
      .p(bound_pattern_types::payload_t'{left.tag, right.tag[0]}),
      .value(value)
  );
endmodule

module bound_cases (
    output bit done
);
  import bound_pattern_types::*;
  logic [7:0] value0;
  logic [7:0] value1;
  wire [7:0] seen0;
  wire [7:0] seen1;
  bound_pattern_dut d0 (
      .tag(),
      .last(),
      .value(value0),
      .seen(seen0)
  );
  bound_pattern_dut d1 (
      .tag(),
      .last(),
      .value(value1),
      .seen(seen1)
  );

  wire [6:0] repeated;
  wire [6:0] bit_tag;
  wire bit_last;
  // Separate formal declarations make each rejection independently observable.
  duplicate_pattern_sink duplicate_bits (
      .p(payload_t'{repeated, repeated[0]}),
      .value(value0)
  );
  bit_loss_pattern_sink bit_loss (
      .p(bit_payload_t'{bit_tag, bit_last}),
      .value(value1)
  );

  wire [2:-1] invalid_select;
  wire [2:-1] invalid_expression_select;
  wire [2:-1] valid_select;
  wire [2:-1] integer_select;
  wire invalid_peer, invalid_expression_peer, valid_peer, integer_peer;
  // A full-width index keeps its value, so it is out of range
  // verilator lint_off SELRANGE
  // verilator lint_off WIDTHTRUNC
  wrapped_index_sink wrapped_index (
      .p(two_bits_t'{invalid_select[64'hffff_ffff], invalid_peer}),
      .value(value0[1:0])
  );
  wrapped_index_sink wrapped_expression (
      .p(two_bits_t'{invalid_expression_select[(64'hffff_fffe+64'd1)], invalid_expression_peer}),
      .value(value1[1:0])
  );
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on SELRANGE
  // A 32-bit index is an integer, so this selects bit -1
  negative_lsb_sink integer_negative (
      .p(two_bits_t'{integer_select[32'hffff_ffff], integer_peer}),
      .value({value0[6], value1[6]})
  );
  negative_lsb_sink valid_negative (
      .p(two_bits_t'{valid_select[-1], valid_peer}),
      .value({value0[7], value1[7]})
  );

  logic [6:0] interface_raw;
  logic [3:0] negative_raw;
  logic low_raw;
  wire [3:0] n;
  wire low;
  assign n = negative_raw;
  assign low = low_raw;
  // verilator lint_off SELRANGE
  negative_index_sink negative (
      .p(two_bits_t'{n[-1], low}),
      .value(2'b10)
  );
  // verilator lint_on SELRANGE
  pattern_leaf_if shared ();
  assign shared.tag = interface_raw;
  pattern_views views (
      .left(shared),
      .right(shared),
      .value(value0)
  );

  initial begin
    interface_raw = 7'h00;
    negative_raw = 4'h0;
    low_raw = 0;
    value0 = 8'hab;
    value1 = 8'h52;
    #1;
    `checkh(seen0, value0);
    `checkh(seen1, value1);
    `checkh(d0.h.tx.data, value0);
    `checkh(d1.h.tx.data, value1);
    `checkh(valid_select[-1], value0[7]);
    `checkh(valid_peer, value1[7]);
    `checkh(integer_select[-1], value0[6]);
    `checkh(integer_peer, value1[6]);
    `checkh(invalid_select[-1], 1'bz);
    `checkh(invalid_peer, 1'bz);
    `checkh(invalid_expression_select[-1], 1'bz);
    `checkh(invalid_expression_peer, 1'bz);
    `checkh(repeated, 7'bzzzzzzz);
    // Component checks preserve the ALL-Z predicate without a concat enable expression.
    `checkh(bit_tag, 7'bzzzzzzz);
    `checkh(bit_last, 1'bz);
    `checkh(shared.tag, interface_raw);
    `checkh(n, negative_raw);
    `checkh(low, low_raw);
    value0 = 8'h36;
    negative_raw = 4'h9;
    low_raw = 1;
    interface_raw = 7'h35;
    value1 = 8'hc9;
    #1;
    `checkh(seen0, value0);
    `checkh(seen1, value1);
    `checkh(valid_select[-1], value0[7]);
    `checkh(valid_peer, value1[7]);
    `checkh(integer_select[-1], value0[6]);
    `checkh(integer_peer, value1[6]);
    `checkh(invalid_select[-1], 1'bz);
    `checkh(invalid_peer, 1'bz);
    `checkh(invalid_expression_select[-1], 1'bz);
    `checkh(invalid_expression_peer, 1'bz);
    `checkh(repeated, 7'bzzzzzzz);
    // Component checks preserve the ALL-Z predicate without a concat enable expression.
    `checkh(bit_tag, 7'bzzzzzzz);
    `checkh(bit_last, 1'bz);
    `checkh(shared.tag, interface_raw);
    `checkh(n, negative_raw);
    `checkh(low, low_raw);
    done = 1;
  end
endmodule

package leaf_types;
  typedef struct packed {
    logic [3:0] high;
    logic [3:0] low;
  } halves_t;
endpackage

interface leaf_driver (
    output wire [7:0] p,
    input wire [7:0] value
);
  assign p = value;
endinterface

// Each backing case has its own formal declaration.
module packed_backing_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind packed_backing_sink leaf_driver driver (
    .p(p),
    .value(value)
);

module basic_backing_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind basic_backing_sink leaf_driver driver (
    .p(p),
    .value(value)
);

module struct_backing_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind struct_backing_sink leaf_driver driver (
    .p(p),
    .value(value)
);

module struct_array_backing_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind struct_array_backing_sink leaf_driver driver (
    .p(p),
    .value(value)
);

module lane_backing_sink (
    input wire [7:0] p,
    input wire [7:0] value
);
endmodule
bind lane_backing_sink leaf_driver driver (
    .p(p),
    .value(value)
);

module passive_leaf_sink (
    input wire [7:0] p,
    output wire [7:0] seen
);
  assign seen = p;
endmodule

module leaf_cases (
    output bit done
);
  import leaf_types::*;

  logic [7:0] value;
  wire [1:0][3:0] packed_net;
  packed_backing_sink packed_backing (
      .p(halves_t'{packed_net[1], packed_net[0]}),
      .value(value)
  );

  wire halves_t struct_net;
  struct_backing_sink struct_backing (
      .p(halves_t'{struct_net[7:4], struct_net[3:0]}),
      .value(value)
  );

  typedef struct packed {
    logic [1:0] high;
    logic [1:0] low;
  } quarter_t;
  wire quarter_t [1:0] struct_array_net;
  struct_array_backing_sink struct_array_backing (
      .p(halves_t'{struct_array_net[1], struct_array_net[0]}),
      .value(value)
  );

  // An ascending range, which ASCRANGE reports
  wire [1:3][3:0] lane_net;
  lane_backing_sink lane_backing (
      .p(halves_t'{lane_net[1], lane_net[3]}),
      .value(value)
  );

  wire [3:0] basic_high;
  wire [3:0] basic_low;
  basic_backing_sink positive (
      .p(halves_t'{basic_high, basic_low}),
      .value(value)
  );

  logic [7:0] forward_value;
  wire [1:0][3:0] forward_net;
  assign forward_net = forward_value;
  wire [7:0] seen;
  passive_leaf_sink forward_reader (
      .p(halves_t'{high: forward_net[1], low: forward_net[0]}),
      .seen(seen)
  );

  initial begin
    for (int step = 0; step < 4; ++step) begin
      value = 8'ha3 ^ {8{step[0]}} ^ (8'(step >> 1) << 4);
      forward_value = 8'h5c ^ {8{step[0]}} ^ 8'(step >> 1);
      #1;
      // Constant selects of a packed-array net receive the bound output driver.
      `checkh(packed_net[1], value[7:4]);
      `checkh(packed_net[0], value[3:0]);
      // Only the selected lanes of an ascending packed-array net receive the driver.
      `checkh(lane_net[1], value[7:4]);
      `checkh(lane_net[2], 4'bzzzz);
      `checkh(lane_net[3], value[3:0]);
      // Selects of a packed-structure net are not destinations.
      `checkh(struct_net.high, 4'bzzzz);
      `checkh(struct_net.low, 4'bzzzz);
      // Nor are elements of a packed-array net of packed structures.
      `checkh(struct_array_net[1], 4'bzzzz);
      `checkh(struct_array_net[0], 4'bzzzz);
      // Separate basic-net leaves must still receive the bound output driver.
      `checkh(basic_high, value[7:4]);
      `checkh(basic_low, value[3:0]);
      `checkh(seen, forward_value);
      `checkh(forward_net[1], forward_value[7:4]);
      `checkh(forward_net[0], forward_value[3:0]);
    end
    done = 1;
  end
endmodule

package member_types;
  typedef struct packed {logic [3:0] n;} inner_t;
  typedef struct packed {
    inner_t m;
    logic tail;
  } outer_t;
  typedef struct packed {
    logic [3:0] high;
    logic low;
  } basic_t;
endpackage

interface member_driver (
    output wire [4:0] p,
    input wire [4:0] value
);
  assign p = value;
endinterface

// Each inverse eligibility check has its own formal declaration.
module nested_member_sink (
    input wire [4:0] p,
    input wire [4:0] value
);
endmodule
bind nested_member_sink member_driver driver (
    .p(p),
    .value(value)
);

module basic_member_sink (
    input wire [4:0] p,
    input wire [4:0] value
);
endmodule
bind basic_member_sink member_driver driver (
    .p(p),
    .value(value)
);

module passive_member_sink (
    input wire [4:0] p,
    output wire [4:0] seen
);
  assign seen = p;
endmodule

module member_cases (
    output bit done
);
  import member_types::*;

  logic [4:0] value;
  wire [3:0] nested_high;
  wire nested_low;
  nested_member_sink negative (
      .p(outer_t'{nested_high, nested_low}),
      .value(value)
  );

  wire [3:0] basic_high;
  wire basic_low;
  basic_member_sink positive (
      .p(basic_t'{basic_high, basic_low}),
      .value(value)
  );

  logic [4:0] forward_value;
  wire [3:0] forward_high;
  wire forward_low;
  assign forward_high = forward_value[4:1];
  assign forward_low = forward_value[0];
  wire [4:0] seen;
  passive_member_sink forward_reader (
      .p(outer_t'{m: forward_high, tail: forward_low}),
      .seen(seen)
  );

  initial begin
    for (int step = 0; step < 4; ++step) begin
      value = 5'h13 ^ {5{step[0]}} ^ 5'(step >> 1);
      forward_value = 5'h0c ^ {5{step[0]}} ^ (5'(step >> 1) << 1);
      #1;
      // A nested member is a legal forward value but not an admitted inverse leaf.
      `checkh(nested_high, 4'bzzzz);
      `checkh(nested_low, 1'bz);
      // This independent positive fails if no port coercion is exercised.
      `checkh(basic_high, value[4:1]);
      `checkh(basic_low, value[0]);
      `checkh(seen, forward_value);
      `checkh(forward_high, forward_value[4:1]);
      `checkh(forward_low, forward_value[0]);
    end
    done = 1;
  end
endmodule

package frame_types;
  typedef logic [1:3][6:0] lanes_t;
  typedef struct packed {
    logic flag;
    logic [4:0] count;
    lanes_t lanes;
    logic [1:0][32:0] words;
  } frame_t;
  // The same bits as basic integral members
  typedef struct packed {
    logic flag;
    logic [4:0] count;
    logic [20:0] lanes;
    logic [65:0] words;
  } flat_t;
endpackage

// Input ports driven by a bound driver of the sink
interface frame_driver (
    output wire [$bits(frame_types::frame_t)-1:0] data,
    input logic [$bits(frame_types::frame_t)-1:0] value
);
  assign data = value;
endinterface
interface frame_sink_if (
    input logic [$bits(frame_types::frame_t)-1:0] data
);
  logic [$bits(frame_types::frame_t)-1:0] data_drv;
endinterface
bind frame_sink_if frame_driver driver (
    .data(data),
    .value(data_drv)
);
module frame_sink_mod (
    input logic [$bits(frame_types::frame_t)-1:0] data
);
  logic [$bits(frame_types::frame_t)-1:0] data_drv;
endmodule
bind frame_sink_mod frame_driver driver (
    .data(data),
    .value(data_drv)
);

// The pattern members are net ports of the instantiating module.
module frame_wire_harness (
    input wire flag,
    input wire [4:0] count,
    input wire frame_types::lanes_t lanes,
    input wire [1:0][32:0] words
);
  frame_sink_if sink (.data(frame_types::frame_t'{flag, count, lanes, words}));
endmodule
// Input ports with only a data type are nets (IEEE 1800-2023 23.2.2.3).
module frame_logic_harness (
    input logic flag,
    input logic [4:0] count,
    input frame_types::lanes_t lanes,
    input logic [1:0][32:0] words
);
  frame_sink_if sink (.data(frame_types::frame_t'{flag, count, lanes, words}));
endmodule
module frame_out_harness (
    output wire flag,
    output wire [4:0] count,
    output wire frame_types::lanes_t lanes,
    output wire [1:0][32:0] words
);
  frame_sink_if sink (.data(frame_types::frame_t'{flag, count, lanes, words}));
endmodule
module frame_flat_harness (
    input wire flag,
    input wire [4:0] count,
    input wire [20:0] lanes,
    input wire [65:0] words
);
  frame_sink_if sink (.data(frame_types::flat_t'{flag, count, lanes, words}));
endmodule
module frame_mod_harness (
    input wire flag,
    input wire [4:0] count,
    input wire frame_types::lanes_t lanes,
    input wire [1:0][32:0] words
);
  frame_sink_mod sink (.data(frame_types::frame_t'{flag, count, lanes, words}));
endmodule
// A member-keyed pattern is a value (IEEE 1800-2023 10.9).
module frame_named_harness (
    input wire flag,
    input wire [4:0] count,
    input wire frame_types::lanes_t lanes,
    input wire [1:0][32:0] words
);
  frame_sink_if sink (
      .data(frame_types::frame_t'{flag: flag, count: count, lanes: lanes, words: words})
  );
endmodule
// Variable ports are values, as an inout cannot connect to a variable (IEEE 1800-2023 23.3.3.3).
module frame_var_harness (
    input wire [$bits(frame_types::frame_t)-1:0] init,
    output logic flag,
    output logic [4:0] count,
    output frame_types::lanes_t lanes,
    output logic [1:0][32:0] words
);
  always_comb {flag, count, lanes, words} = init;
  frame_sink_if sink (.data(frame_types::frame_t'{flag, count, lanes, words}));
endmodule

module frame_cases(output bit done);
  import frame_types::*;
  localparam int STEPS = 4;
  function automatic frame_t frame_at(int step);
    return {31'h5a3c_1e0f, 31'h2b6d_4c97, 31'h1357_9bdf} ^ {93{step[0]}} ^ (93'(step) << 40);
  endfunction

  wire wire_flag;
  wire [4:0] wire_count;
  wire lanes_t wire_lanes;
  wire [1:0][32:0] wire_words;
  frame_wire_harness wire_ports (
      .flag(wire_flag),
      .count(wire_count),
      .lanes(wire_lanes),
      .words(wire_words)
  );
  bit wire_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      frame_t frame;
      frame = frame_at(step);
      wire_ports.sink.data_drv = frame;
      #1;
      `checkh({wire_flag, wire_count, wire_lanes, wire_words}, frame);
    end
    wire_done = 1;
  end

  wire logic_flag;
  wire [4:0] logic_count;
  wire lanes_t logic_lanes;
  wire [1:0][32:0] logic_words;
  frame_logic_harness logic_ports (
      .flag(logic_flag),
      .count(logic_count),
      .lanes(logic_lanes),
      .words(logic_words)
  );
  bit logic_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      logic_ports.sink.data_drv = ~frame_at(step);
      #1;
      `checkh({logic_flag, logic_count, logic_lanes, logic_words}, ~frame_at(step));
    end
    logic_done = 1;
  end

  wire out_flag;
  wire [4:0] out_count;
  wire lanes_t out_lanes;
  wire [1:0][32:0] out_words;
  frame_out_harness out_ports (
      .flag(out_flag),
      .count(out_count),
      .lanes(out_lanes),
      .words(out_words)
  );
  bit out_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      frame_t frame;
      frame = frame_at(step);
      out_ports.sink.data_drv = {frame[45:0], frame[92:46]};
      #1;
      `checkh({out_flag, out_count, out_lanes, out_words}, {frame[45:0], frame[92:46]});
    end
    out_done = 1;
  end

  wire flat_flag;
  wire [4:0] flat_count;
  wire [20:0] flat_lanes;
  wire [65:0] flat_words;
  frame_flat_harness flat_ports (
      .flag(flat_flag),
      .count(flat_count),
      .lanes(flat_lanes),
      .words(flat_words)
  );
  bit flat_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      flat_ports.sink.data_drv = frame_at(step) ^ 93'h1f_0000_0000;
      #1;
      `checkh({flat_flag, flat_count, flat_lanes, flat_words}, frame_at(step) ^ 93'h1f_0000_0000);
    end
    flat_done = 1;
  end

  wire mod_flag;
  wire [4:0] mod_count;
  wire lanes_t mod_lanes;
  wire [1:0][32:0] mod_words;
  frame_mod_harness mod_ports (
      .flag(mod_flag),
      .count(mod_count),
      .lanes(mod_lanes),
      .words(mod_words)
  );
  bit mod_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      mod_ports.sink.data_drv = frame_at(step) ^ 93'h3_0f0f_0f0f;
      #1;
      `checkh({mod_flag, mod_count, mod_lanes, mod_words}, frame_at(step) ^ 93'h3_0f0f_0f0f);
    end
    mod_done = 1;
  end

  // Local packed-array nets of the instantiating module
  wire local_flag;
  wire [4:0] local_count;
  wire lanes_t local_lanes;
  wire [1:0][32:0] local_words;
  frame_sink_mod local_sink (.data(frame_t'{local_flag, local_count, local_lanes, local_words}));
  bit local_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      local_sink.data_drv = ~frame_at(step) ^ 93'h7;
      #1;
      `checkh({local_flag, local_count, local_lanes, local_words}, ~frame_at(step) ^ 93'h7);
    end
    local_done = 1;
  end

  wire named_flag;
  wire [4:0] named_count;
  wire lanes_t named_lanes;
  wire [1:0][32:0] named_words;
  frame_named_harness named_ports (
      .flag(named_flag),
      .count(named_count),
      .lanes(named_lanes),
      .words(named_words)
  );
  bit named_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      named_ports.sink.data_drv = frame_at(step);
      #1;
      `checkh(named_flag, 1'bz);
      `checkh(named_count, 5'bzzzzz);
      `checkh(named_lanes, {21{1'bz}});
      `checkh(named_words, {66{1'bz}});
    end
    named_done = 1;
  end

  logic [$bits(frame_t)-1:0] var_init;
  wire var_flag;
  wire [4:0] var_count;
  wire lanes_t var_lanes;
  wire [1:0][32:0] var_words;
  frame_var_harness var_ports (
      .init(var_init),
      .flag(var_flag),
      .count(var_count),
      .lanes(var_lanes),
      .words(var_words)
  );
  bit var_done;
  initial begin
    for (int step = 0; step < STEPS; ++step) begin
      var_ports.sink.data_drv = frame_at(step);
      var_init = ~frame_at(step) ^ 93'h5;
      #1;
      `checkh({var_flag, var_count, var_lanes, var_words}, var_init);
    end
    var_done = 1;
  end

  assign done = &{wire_done, logic_done, out_done, flat_done, mod_done, local_done, named_done,
                  var_done};
endmodule

// A sink driving its input port and reading it back sees a force of a net of the pattern it
// connects
interface force_pattern_driver (
    output wire [1:0] p,
    input wire en
);
  assign p = en ? 2'b10 : 2'bzz;
endinterface
module force_pattern_sink (
    input wire [1:0] p,
    input wire en,
    output wire [1:0] seen
);
  assign seen = p;
endmodule
bind force_pattern_sink force_pattern_driver driver (
    .p(p),
    .en(en)
);

// A pattern of a net port of the parent and a local net drives both nets through the collapse
// of the port with them
module force_mixed_wrap (
    input wire parent_p,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule

// Such a pattern of a net that is forced stays an input value, so the port sees the force but
// drives neither net
module force_mixed_forced_wrap (
    input wire parent_p,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule

// Likewise where the force is of the net an input port of the pattern is connected to
module force_outer_wrap (
    input wire parent_in,
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, parent_in}),
      .en(en),
      .seen(seen)
  );
endmodule

// A release with no force leaves the pattern collapsed, driving both nets
module force_release_wrap (
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule

module force_cases(output bit done);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  logic en = 1;
  wire a, b;
  wire [1:0] seen;
  wire [1:0] value_seen;
  force_pattern_sink sink (
      .p(ab_t'{a, b}),
      .en(en),
      .seen(seen)
  );
  // Members backed by elements of a packed-array net
  wire [1:0][0:0] lanes;
  wire [1:0] lanes_seen;
  force_pattern_sink lanes_sink (
      .p(ab_t'{lanes[1], lanes[0]}),
      .en(en),
      .seen(lanes_seen)
  );
  // A value connection keeps the port an input
  force_pattern_sink value_only (
      .p(2'b00),
      .en(en),
      .seen(value_seen)
  );
  wire mixed_parent;
  wire [1:0] mixed_seen;
  force_mixed_wrap mixed (
      .parent_p(mixed_parent),
      .en(en),
      .seen(mixed_seen)
  );
  wire forced_parent;
  wire [1:0] forced_seen;
  force_mixed_forced_wrap mixed_forced (
      .parent_p(forced_parent),
      .en(en),
      .seen(forced_seen)
  );
  logic outer_en = 0;
  wire outer_in, outer_parent;
  wire [1:0] outer_seen;
  force_outer_wrap outer (
      .parent_in(outer_in),
      .en(outer_en),
      .parent_p(outer_parent),
      .seen(outer_seen)
  );
  wire release_parent;
  wire [1:0] release_seen;
  force_release_wrap released (
      .en(en),
      .parent_p(release_parent),
      .seen(release_seen)
  );
  initial begin
    #1;
    `checkh({mixed_parent, mixed.n}, 2'b10);
    `checkh(mixed_seen, 2'b10);
    `checkh(forced_seen, 2'b10);
    `checkh({release_parent, released.n}, 2'b10);
    force mixed_forced.n = 1'b1;
    force outer_in = 1'b1;
    release released.n;
    #1;
    `checkh(forced_seen, 2'b11);
    `checkh(outer_seen, 2'b01);
    `checkh({release_parent, released.n}, 2'b10);
    `checkh(release_seen, 2'b10);
    release mixed_forced.n;
    release outer_in;
  end
  initial begin
    #1;
    `checkh({a, b}, 2'b10);
    `checkh(seen, 2'b10);
    `checkh(lanes, 2'b10);
    `checkh(lanes_seen, 2'b10);
    force b = 1'b1;
    force lanes[0] = 1'b1;
    #1;
    `checkh({a, b}, 2'b11);
    `checkh(seen, 2'b11);
    `checkh(lanes, 2'b11);
    `checkh(lanes_seen, 2'b11);
    release b;
    release lanes[0];
    #1;
    `checkh({a, b}, 2'b10);
    `checkh(seen, 2'b10);
    `checkh(lanes, 2'b10);
    `checkh(lanes_seen, 2'b10);
    done = 1;
  end
endmodule

// A local pattern returning the drive itself keeps its connection where it shares a net with a
// pattern of a net port of the parent, so both sinks see a force of the shared net. The pattern
// of the net port, sharing the net with another written connection, keeps its connection too,
// and drives neither net.
interface overlap_pattern_driver (
    output wire [1:0] p,
    input wire [1:0] value,
    input bit en
);
  assign p = en ? value : 'z;
endinterface
module overlap_pattern_sink (
    input wire [1:0] p,
    input wire [1:0] value,
    input bit en,
    output wire [1:0] seen
);
  assign seen = p;
endmodule
bind overlap_pattern_sink overlap_pattern_driver driver (
    .p(p),
    .value(value),
    .en(en)
);

module overlap_pattern_wrap (
    input wire parent_p,
    input bit en_a,
    input bit en_b,
    input wire [1:0] value_a,
    input wire [1:0] value_b,
    output wire [1:0] seen_a,
    output wire [1:0] seen_b
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n, out_b;
  wire [1:0] value_seen;
  overlap_pattern_sink x (
      .p(ab_t'{parent_p, n}),
      .value(value_a),
      .en(en_a),
      .seen(seen_a)
  );
  overlap_pattern_sink y (
      .p(ab_t'{out_b, n}),
      .value(value_b),
      .en(en_b),
      .seen(seen_b)
  );
  // A value connection keeps the port an input
  overlap_pattern_sink value_only (
      .p(2'b00),
      .value(2'b00),
      .en(1'b0),
      .seen(value_seen)
  );
endmodule

// The same with no force of the shared net
module overlap_unforced_wrap (
    input wire parent_p,
    input bit en_a,
    input bit en_b,
    input wire [1:0] value_a,
    input wire [1:0] value_b,
    output wire [1:0] seen_a,
    output wire [1:0] seen_b
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n, out_b;
  wire [1:0] value_seen;
  overlap_pattern_sink x (
      .p(ab_t'{parent_p, n}),
      .value(value_a),
      .en(en_a),
      .seen(seen_a)
  );
  overlap_pattern_sink y (
      .p(ab_t'{out_b, n}),
      .value(value_b),
      .en(en_b),
      .seen(seen_b)
  );
  // A value connection keeps the port an input
  overlap_pattern_sink value_only (
      .p(2'b00),
      .value(2'b00),
      .en(1'b0),
      .seen(value_seen)
  );
endmodule

module overlap_cases(output bit done);
  wire parent_p;
  wire [1:0] seen_a, seen_b;
  bit en_a = 0, en_b = 1;
  logic [1:0] value_a = 2'b11, value_b = 2'b10;
  overlap_pattern_wrap wrap (
      .parent_p(parent_p),
      .en_a(en_a),
      .en_b(en_b),
      .value_a(value_a),
      .value_b(value_b),
      .seen_a(seen_a),
      .seen_b(seen_b)
  );
  initial begin
    #1;
    `checkh(seen_a, 2'b00);
    `checkh(seen_b, 2'b10);
    force wrap.n = 1'b1;
    #1;
    `checkh(seen_a, 2'b01);
    `checkh(seen_b, 2'b11);
    release wrap.n;
    #1;
    `checkh(seen_a, 2'b00);
    `checkh(seen_b, 2'b10);
    en_a = 1;
    en_b = 0;
    #1;
    `checkh(seen_a, 2'b11);
    `checkh(seen_b, 2'b00);
    `checkh(parent_p, 1'b0);
    `checkh(wrap.n, 1'b0);
    done = 1;
  end
  wire unforced_parent;
  wire [1:0] unforced_a, unforced_b;
  bit unforced_en_a = 0, unforced_en_b = 1;
  overlap_unforced_wrap unforced (
      .parent_p(unforced_parent),
      .en_a(unforced_en_a),
      .en_b(unforced_en_b),
      .value_a(value_a),
      .value_b(value_b),
      .seen_a(unforced_a),
      .seen_b(unforced_b)
  );
  initial begin
    #1;
    `checkh(unforced_a, 2'b00);
    `checkh(unforced_b, 2'b10);
    unforced_en_a = 1;
    unforced_en_b = 0;
    #1;
    `checkh(unforced_a, 2'b11);
    `checkh(unforced_parent, 1'b0);
    `checkh(unforced.n, 1'b0);
  end
endmodule

// A force of a net of the pattern, of an input port of another instance connected to one, also
// through further instances, or of one connected to the net an input port of the pattern is
// connected to, keeps the pattern an input value: the port sees the force, and after the release
// the value of the drivers of the net, only a z until the sink drives the port
module force_net_wrap (
    input wire parent_p,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  assign n = 1'bz;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule
module force_tap (
    input wire p
);
endmodule
module force_tap_wrap (
    input wire parent_p,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  assign n = 1'bz;
  force_tap tap (.p(n));
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule
module force_tap_leaf (
    input wire p
);
endmodule
module force_tap_mid (
    input wire p
);
  force_tap_leaf leaf (.p(p));
endmodule
module force_nested_wrap (
    input wire parent_p,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  assign n = 1'bz;
  force_tap_mid tap (.p(n));
  force_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .seen(seen)
  );
endmodule
module force_outer_tap (
    input wire p
);
endmodule
module force_outer_tap_wrap (
    input wire parent_in,
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, parent_in}),
      .en(en),
      .seen(seen)
  );
endmodule

// A written input port connected to a bit of a net port of the parent drives that bit, also
// where a pattern of another bit of the port stays an input value, here for a force of an
// instance of a module that another instance connects to that other bit
interface bit_driver (
    output wire p
);
  assign p = 1'b1;
endinterface
module bit_sink (
    input wire p
);
endmodule
bind bit_sink bit_driver driver (.p(p));
module force_shared_tap (
    input wire p
);
endmodule
module shared_port_wrap (
    input wire [1:0] q,
    input wire en,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  bit_sink written (.p(q[1]));
  force_pattern_sink sink (
      .p(ab_t'{q[0], n}),
      .en(en),
      .seen(seen)
  );
endmodule

// A pattern of a net an input port of another instance is connected to, never forced, drives
// both nets, as does one where a force of a port of another instance cannot write a net of the
// pattern: of a port connected to an expression of the net, or of a variable port
module unforced_tap (
    input wire p
);
endmodule
module unforced_tap_wrap (
    input wire [1:0] value,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  unforced_tap tap (.p(n));
  overlap_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .value(value),
      .en(1'b1),
      .seen(seen)
  );
endmodule
// A force of the port of a pattern sharing a net with the pattern of a sink keeps both input
// values, also where the port does not drive its pattern
module force_value_tap (
    input wire [1:0] p,
    output wire [1:0] seen
);
  assign seen = p;
endmodule
module shared_value_wrap (
    input wire [1:0] value,
    output wire parent_p,
    output wire [1:0] tap_seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n, other;
  assign other = 1'bz;
  force_value_tap tap (
      .p(ab_t'{other, n}),
      .seen(tap_seen)
  );
  overlap_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .value(value),
      .en(1'b1),
      .seen()
  );
endmodule
module force_index_tap (
    input wire p
);
endmodule
module force_expr_tap (
    input wire p
);
endmodule
module force_var_tap (
    input var logic p
);
endmodule
module unwritten_tap_wrap (
    input wire [1:0] value,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  logic [1:0] bus = 2'b10;
  force_index_tap index_tap (.p(bus[n]));
  force_expr_tap expr_tap (.p(~n));
  force_var_tap var_tap (.p(n));
  overlap_pattern_sink sink (
      .p(ab_t'{parent_p, n}),
      .value(value),
      .en(1'b1),
      .seen(seen)
  );
endmodule

// Likewise where that input port is connected by a hierarchical reference
module force_hier_tap (
    input wire p
);
endmodule
module force_hier_wrap (
    input wire parent_in,
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, parent_in}),
      .en(en),
      .seen(seen)
  );
endmodule
module hier_holder (
    input wire en,
    output wire [1:0] seen
);
  wire parent_p;
  force_hier_wrap wrap (
      .parent_in(tap_cases.hier_in),
      .en(en),
      .parent_p(parent_p),
      .seen(seen)
  );
endmodule

// Likewise where the force is of the net the hierarchical reference names
module force_hier_direct_wrap (
    input wire parent_in,
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, parent_in}),
      .en(en),
      .seen(seen)
  );
endmodule
module hier_direct_holder (
    input wire en,
    output wire [1:0] seen
);
  wire parent_p;
  force_hier_direct_wrap wrap (
      .parent_in(tap_cases.hier_direct_in),
      .en(en),
      .parent_p(parent_p),
      .seen(seen)
  );
endmodule

// Likewise where the force is of an element of an unpacked array of nets an input port of the
// pattern is connected to
module force_element_wrap (
    input wire parent_in,
    input wire en,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  force_pattern_sink sink (
      .p(ab_t'{parent_p, parent_in}),
      .en(en),
      .seen(seen)
  );
endmodule

// Likewise where the force is of the input port of the pattern itself, so the nets of the pattern
// keep their own value
interface monitored_driver (
    output wire [1:0] p,
    input wire en
);
  assign p = en ? 2'b10 : 2'bzz;
endinterface
module port_force_monitor (
    input wire [1:0] q,
    input bit go
);
  always @(go)
    if (go) force q = 2'b01;
    else release q;
endmodule
module monitored_sink (
    input wire [1:0] p,
    input wire en,
    input bit go,
    output wire [1:0] seen
);
  assign seen = p;
endmodule
bind monitored_sink monitored_driver driver (
    .p(p),
    .en(en)
);
bind monitored_sink port_force_monitor monitor (
    .q(p),
    .go(go)
);
module monitored_wrap (
    input wire en,
    input bit go,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire n;
  assign n = 1'bz;
  monitored_sink sink (
      .p(ab_t'{parent_p, n}),
      .en(en),
      .go(go),
      .seen(seen)
  );
  // The constant-connected instance has no external nets to drive
  monitored_sink value_only (
      .p(2'b00),
      .en(1'b0),
      .go(1'b0),
      .seen()
  );
endmodule

// A force of a port connected through a conversion of a net of the pattern cannot write the net
module force_cast_tap (
    input wire p
);
endmodule
module force_narrow_tap (
    input wire p
);
endmodule
module converted_tap_wrap (
    input wire [1:0] value,
    output wire parent_p,
    output wire [1:0] seen
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire [1:0] q;
  force_cast_tap cast_tap (.p(1'(q)));
  force_narrow_tap narrow_tap (.p(q));
  overlap_pattern_sink sink (
      .p(ab_t'{parent_p, q[0]}),
      .value(value),
      .en(1'b1),
      .seen(seen)
  );
endmodule

// A force of the port of a pattern keeps the pattern of another sink sharing one of its nets an
// input value too, so neither drives the nets, also where they are net ports of the parent, or
// the forced port has no driver
interface merge_driver (
    input bit en,
    input bit [1:0] value,
    output wire [1:0] p
);
  assign p = en ? value : 2'bzz;
endinterface
module merge_sink (
    input bit en,
    input bit [1:0] value,
    input wire [1:0] p
);
endmodule
bind merge_sink merge_driver driver (
    .en(en),
    .value(value),
    .p(p)
);
module merge_monitor (
    input bit go,
    input wire [1:0] q
);
  always @(go)
    if (go) force q = 2'b01;
    else release q;
endmodule
module merge_deep_monitor (
    input wire [1:0] p,
    input bit go
);
  merge_monitor monitor (
      .q(p),
      .go(go)
  );
endmodule
module merge_return_tap (
    input bit go,
    input bit en,
    input wire [1:0] p
);
  merge_deep_monitor nested (
      .p(p),
      .go(go)
  );
endmodule
bind merge_return_tap merge_driver driver (
    .en(en),
    .value(2'b00),
    .p(p)
);
module merge_value_tap (
    input bit go,
    input wire [1:0] p
);
  merge_deep_monitor nested (
      .p(p),
      .go(go)
  );
endmodule
module merge_return_wrap (
    input bit go,
    input bit tap_en,
    input bit [1:0] value,
    output wire a
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire b, c;
  assign a = 1'bz;
  assign b = 1'bz;
  assign c = 1'bz;
  merge_return_tap tap (
      .p(ab_t'{c, b}),
      .go(go),
      .en(tap_en)
  );
  merge_sink sink (
      .p(ab_t'{a, b}),
      .en(1'b1),
      .value(value)
  );
endmodule
module merge_port_wrap (
    input bit go,
    input bit tap_en,
    input bit [1:0] value,
    output wire a,
    output wire b
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire c;
  assign a = 1'bz;
  assign b = 1'bz;
  assign c = 1'bz;
  merge_return_tap tap (
      .p(ab_t'{c, b}),
      .go(go),
      .en(tap_en)
  );
  merge_sink sink (
      .p(ab_t'{a, b}),
      .en(1'b1),
      .value(value)
  );
endmodule
// The port of such a pattern drives only what its own drivers write, not where they only drive
// a z, or other bits, so a sink sharing the other nets still drives them
interface z_only_driver (
    output wire [1:0] p
);
  assign p = 2'bzz;
endinterface
module z_only_tap (
    input bit go,
    input wire [1:0] p
);
  merge_deep_monitor nested (
      .p(p),
      .go(go)
  );
endmodule
bind z_only_tap z_only_driver driver (.p(p));
interface upper_driver (
    input bit en,
    output wire p
);
  assign p = en ? 1'b1 : 1'bz;
endinterface
module upper_tap (
    input bit go,
    input bit en,
    input wire [1:0] p
);
  merge_deep_monitor nested (
      .p(p),
      .go(go)
  );
endmodule
bind upper_tap upper_driver driver (
    .en(en),
    .p(p[1])
);
module own_driver_wrap (
    input bit go,
    input bit en,
    input bit [1:0] value,
    output wire [1:0] z_nets,
    output wire [1:0] upper_nets
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire z_other, upper_other;
  assign {z_nets, z_other, upper_nets, upper_other} = 6'bzzzzzz;
  z_only_tap z_tap (
      .p(ab_t'{z_other, z_nets[0]}),
      .go(go)
  );
  merge_sink z_sink (
      .p(z_nets),
      .en(1'b1),
      .value(value)
  );
  upper_tap up_tap (
      .p(ab_t'{upper_other, upper_nets[0]}),
      .go(go),
      .en(en)
  );
  merge_sink upper_sink (
      .p(upper_nets),
      .en(1'b1),
      .value(value)
  );
endmodule
module merge_value_wrap (
    input bit go,
    input bit [1:0] value,
    output wire a
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire b, c;
  assign a = 1'bz;
  assign b = 1'bz;
  assign c = 1'bz;
  merge_value_tap tap (
      .p(ab_t'{c, b}),
      .go(go)
  );
  merge_sink sink (
      .p(ab_t'{a, b}),
      .en(1'b1),
      .value(value)
  );
endmodule

// Likewise where a forced port of an instance array element is connected to a slice of a
// concatenation of the nets, but not where a force writes a variable output port connected to
// a net of the pattern, as the port is not one net with it
module array_force_tap (
    input bit go,
    input wire [1:0] p
);
  always @(go)
    if (go) force p = 2'b00;
    else release p;
endmodule
module var_output_force (
    input bit go,
    output var logic q
);
  always @(go)
    if (go) force q = 1'b0;
    else release q;
endmodule
// Likewise where a forced output port of an instance array element is connected to a
// concatenation of a net of the pattern, or where the forced input ports of an instance array
// are connected to a concatenation of two patterned ports
module array_output_force (
    input bit go,
    output wire o
);
  always @(go)
    if (go) force o = 1'b1;
    else release o;
endmodule
module array_pair_monitor (
    input bit go,
    input wire [1:0] q
);
  always @(go)
    if (go) force q = 2'b01;
    else release q;
endmodule
module array_pair_tap (
    input bit go,
    input wire [1:0] x,
    input wire [1:0] y
);
  array_pair_monitor monitor[1:0] (
      .go(go),
      .q({x, y})
  );
endmodule
interface array_pair_driver (
    output wire [1:0] p
);
  assign p = 2'b01;
endinterface
bind array_pair_tap array_pair_driver x_driver (.p(x));
bind array_pair_tap array_pair_driver y_driver (.p(y));
module array_tap_wrap (
    input bit go,
    input bit [1:0] value,
    output wire a,
    output wire var_a,
    output wire out_b,
    output wire out_c,
    output wire out_d,
    output wire pair_b,
    output wire pair_c,
    output wire pair_d,
    output wire pair_e
);
  typedef struct packed {
    logic a;
    logic b;
  } ab_t;
  wire b, c, d, e, var_b;
  assign {a, b, c, d, e} = 5'bzzzzz;
  assign {out_b, out_c, out_d, pair_b, pair_c, pair_d, pair_e} = 7'bzzzzzzz;
  array_output_force out_force[1:0] (
      .go(go),
      .o({out_b, out_d})
  );
  overlap_pattern_sink out_sink (
      .p(ab_t'{out_c, out_b}),
      .value(2'b11),
      .en(1'b1),
      .seen()
  );
  array_pair_tap pair_tap (
      .go(go),
      .x(ab_t'{pair_c, pair_b}),
      .y(ab_t'{pair_e, pair_d})
  );
  array_force_tap tap[1:0] (
      .go(go),
      .p({c, d, e, b})
  );
  overlap_pattern_sink sink (
      .p(ab_t'{a, b}),
      .value(value),
      .en(1'b1),
      .seen()
  );
  var_output_force var_tap (
      .go(go),
      .q(var_b)
  );
  overlap_pattern_sink var_sink (
      .p(ab_t'{var_a, var_b}),
      .value(value),
      .en(1'b1),
      .seen()
  );
endmodule

module tap_cases(output bit done);
  logic en = 1;
  wire net_parent, tap_parent, nested_parent;
  wire [1:0] net_seen, tap_seen, nested_seen;
  force_net_wrap net (
      .parent_p(net_parent),
      .en(en),
      .seen(net_seen)
  );
  force_tap_wrap tapped (
      .parent_p(tap_parent),
      .en(en),
      .seen(tap_seen)
  );
  force_nested_wrap nested (
      .parent_p(nested_parent),
      .en(en),
      .seen(nested_seen)
  );
  wire outer_in, outer_parent;
  wire [1:0] outer_seen;
  assign outer_in = 1'bz;
  force_outer_tap outer_tap (.p(outer_in));
  force_outer_tap_wrap outer (
      .parent_in(outer_in),
      .en(en),
      .parent_p(outer_parent),
      .seen(outer_seen)
  );
  wire hier_in;
  wire [1:0] hier_seen;
  assign hier_in = 1'bz;
  wire hier_direct_in;
  wire [1:0] hier_direct_seen;
  assign hier_direct_in = 1'bz;
  hier_direct_holder direct_holder (
      .en(en),
      .seen(hier_direct_seen)
  );
  force_hier_tap hier_tap (.p(hier_in));
  hier_holder holder (
      .en(en),
      .seen(hier_seen)
  );
  wire elements[0:1];
  wire element_parent;
  wire [1:0] element_seen;
  force_element_wrap element (
      .parent_in(elements[0]),
      .en(en),
      .parent_p(element_parent),
      .seen(element_seen)
  );
  bit go = 0;
  wire monitored_parent;
  wire [1:0] monitored_seen;
  monitored_wrap monitored (
      .en(en),
      .go(go),
      .parent_p(monitored_parent),
      .seen(monitored_seen)
  );
  initial begin
    #1;
    `checkh(net_seen, 2'b10);
    `checkh(tap_seen, 2'b10);
    `checkh(nested_seen, 2'b10);
    `checkh(outer_seen, 2'b10);
    `checkh(hier_seen, 2'b10);
    `checkh(hier_direct_seen, 2'b10);
    `checkh(element_seen, 2'b10);
    `checkh(monitored_seen, 2'b10);
    // The sink does not drive the nets of its pattern; the parent net keeps no drive state, so
    // its check shows only that it is not driven high
    `checkh(monitored_parent, 1'bz);
    `checkh(monitored.n, 1'bz);
    en = 0;
    force net.n = 1'b1;
    force tapped.tap.p = 1'b1;
    force nested.tap.leaf.p = 1'b1;
    force outer_tap.p = 1'b1;
    force hier_tap.p = 1'b1;
    force hier_direct_in = 1'b1;
    force elements[0] = 1'b1;
    go = 1;
    #1;
    `checkh(hier_in, 1'b1);
    `checkh(hier_seen[0], 1'b1);
    `checkh(hier_direct_seen[0], 1'b1);
    `checkh(elements[0], 1'b1);
    `checkh(element_seen[0], 1'b1);
    `checkh(monitored_seen, 2'b01);
    `checkh(monitored.n, 1'bz);
    `checkh(net_seen[0], 1'b1);
    `checkh(tapped.n, 1'b1);
    `checkh(tap_seen[0], 1'b1);
    `checkh(nested.n, 1'b1);
    `checkh(nested_seen[0], 1'b1);
    `checkh(outer_in, 1'b1);
    `checkh(outer_seen[0], 1'b1);
    release net.n;
    release tapped.tap.p;
    release nested.tap.leaf.p;
    release outer_tap.p;
    release hier_tap.p;
    release hier_direct_in;
    release elements[0];
    go = 0;
    #1;
    `checkh(hier_in, 1'bz);
    `checkh(hier_direct_in, 1'bz);
    `checkh(monitored.sink.p, 2'bzz);
    `checkh(net.n, 1'bz);
    `checkh(tapped.n, 1'bz);
    `checkh(nested.n, 1'bz);
    `checkh(outer_in, 1'bz);
    en = 1;
    #1;
    `checkh(net_seen, 2'b10);
    `checkh(tap_seen, 2'b10);
    `checkh(nested_seen, 2'b10);
    `checkh(outer_seen, 2'b10);
    `checkh(hier_seen, 2'b10);
    `checkh(hier_direct_seen, 2'b10);
    `checkh(monitored_seen, 2'b10);
    done = 1;
  end
  wire [1:0] shared, shared_seen;
  wire unrelated;
  shared_port_wrap shared_wrap (
      .q(shared),
      .en(1'b1),
      .seen(shared_seen)
  );
  force_shared_tap shared_tap (.p(shared[0]));
  force_shared_tap unrelated_tap (.p(unrelated));
  // The constant-connected instance has no external nets to drive
  bit_sink value_bit (.p(1'b0));
  initial begin
    #1;
    `checkh(shared, 2'b1z);
    `checkh(shared_seen, 2'b10);
    force unrelated_tap.p = 1'b1;
    #1;
    `checkh(shared, 2'b1z);
    `checkh(shared_seen, 2'b10);
    release unrelated_tap.p;
  end
  logic [1:0] unforced_value = 2'b11;
  wire unforced_parent, unwritten_parent;
  wire [1:0] unforced_seen, unwritten_seen;
  unforced_tap_wrap unforced (
      .value(unforced_value),
      .parent_p(unforced_parent),
      .seen(unforced_seen)
  );
  unwritten_tap_wrap unwritten (
      .value(unforced_value),
      .parent_p(unwritten_parent),
      .seen(unwritten_seen)
  );
  force_index_tap unconnected_tap (.p());
  bit merge_go = 0, merge_tap_en = 0;
  logic [1:0] merge_value = 2'b11;
  wire merge_a, through_a, port_a, port_b;
  wire array_a, array_var_a;
  wire array_out_b, array_out_c, array_out_d;
  wire array_pair_b, array_pair_c, array_pair_d, array_pair_e;
  // Constant-connected instances, with no external nets to drive
  array_pair_tap pair_only (
      .go(1'b0),
      .x(2'b00),
      .y(2'b00)
  );
  array_tap_wrap arrays (
      .go(merge_go),
      .value(merge_value),
      .a(array_a),
      .var_a(array_var_a),
      .out_b(array_out_b),
      .out_c(array_out_c),
      .out_d(array_out_d),
      .pair_b(array_pair_b),
      .pair_c(array_pair_c),
      .pair_d(array_pair_d),
      .pair_e(array_pair_e)
  );
  wire [1:0] own_z_nets, own_upper_nets;
  own_driver_wrap own (
      .go(merge_go),
      .en(merge_tap_en),
      .value(merge_value),
      .z_nets(own_z_nets),
      .upper_nets(own_upper_nets)
  );
  // Constant-connected instances, with no external nets to drive
  z_only_tap z_only (
      .p(2'b00),
      .go(1'b0)
  );
  upper_tap upper_only (
      .p(2'b00),
      .go(1'b0),
      .en(1'b0)
  );
  merge_port_wrap port_merged (
      .go(merge_go),
      .tap_en(merge_tap_en),
      .value(merge_value),
      .a(port_a),
      .b(port_b)
  );
  merge_return_wrap merged (
      .go(merge_go),
      .tap_en(merge_tap_en),
      .value(merge_value),
      .a(merge_a)
  );
  merge_value_wrap through (
      .go(merge_go),
      .value(merge_value),
      .a(through_a)
  );
  // The constant-connected instances have no external nets to drive
  merge_return_tap return_only (
      .p(2'b00),
      .go(1'b0),
      .en(1'b0)
  );
  merge_sink sink_only (
      .p(2'b00),
      .en(1'b0),
      .value(2'b00)
  );
  initial begin
    #1;
    `checkh(merge_a, 1'bz);
    `checkh(merged.b, 1'bz);
    `checkh(port_a, 1'bz);
    `checkh(port_b, 1'bz);
    `checkh(through_a, 1'bz);
    `checkh(through.b, 1'bz);
    `checkh(own_z_nets, 2'b11);
    `checkh(own_upper_nets, 2'b11);
    `checkh(array_a, 1'bz);
    `checkh(arrays.b, 1'bz);
    `checkh(array_var_a, 1'b1);
    `checkh(array_out_c, 1'bz);
    `checkh(array_pair_c, 1'bz);
    `checkh(array_pair_b, 1'bz);
    `checkh(array_pair_e, 1'bz);
    `checkh(array_pair_d, 1'bz);
    merge_go = 1;
    #1;
    `checkh(merge_a, 1'bz);
    `checkh(port_a, 1'bz);
    `checkh(through_a, 1'bz);
    `checkh(array_a, 1'bz);
    merge_value = 2'b10;
    #1;
    `checkh(merge_a, 1'bz);
    `checkh(through_a, 1'bz);
    `checkh(array_a, 1'bz);
    `checkh(array_var_a, 1'b1);
    `checkh(array_out_c, 1'bz);
    `checkh({array_out_b, array_out_d}, 2'b11);
    `checkh(array_pair_c, 1'bz);
    `checkh(array_pair_b, 1'bz);
    `checkh(array_pair_e, 1'bz);
    `checkh(array_pair_d, 1'bz);
    merge_go = 0;
  end
  wire shared_value_parent;
  wire [1:0] shared_value_seen;
  shared_value_wrap shared_value (
      .value(unforced_value),
      .parent_p(shared_value_parent),
      .tap_seen(shared_value_seen)
  );
  wire converted_parent;
  wire [1:0] converted_seen;
  converted_tap_wrap converted (
      .value(unforced_value),
      .parent_p(converted_parent),
      .seen(converted_seen)
  );
  initial begin
    #1;
    `checkh({unforced_parent, unforced.n}, 2'b11);
    `checkh(unforced_seen, 2'b11);
    `checkh({unwritten_parent, unwritten.n}, 2'b11);
    `checkh(unwritten_seen, 2'b11);
    `checkh({converted_parent, converted.q[0]}, 2'b11);
    `checkh(shared_value_parent, 1'bz);
    `checkh(shared_value.n, 1'bz);
    force unwritten.index_tap.p = 1'b0;
    force unwritten.expr_tap.p = 1'b0;
    force unwritten.var_tap.p = 1'b0;
    force converted.cast_tap.p = 1'b0;
    force converted.narrow_tap.p = 1'b0;
    force shared_value.tap.p = 2'b00;
    unforced_value = 2'b01;
    #1;
    `checkh({unforced_parent, unforced.n}, 2'b01);
    `checkh(unforced_seen, 2'b01);
    `checkh({unwritten_parent, unwritten.n}, 2'b01);
    `checkh(unwritten_seen, 2'b01);
    `checkh({converted_parent, converted.q[0]}, 2'b01);
    `checkh(converted_seen, 2'b01);
    `checkh(shared_value_parent, 1'bz);
    `checkh(shared_value_seen, 2'b00);
    release unwritten.index_tap.p;
    release unwritten.expr_tap.p;
    release unwritten.var_tap.p;
    release converted.cast_tap.p;
    release converted.narrow_tap.p;
    release shared_value.tap.p;
  end
endmodule

module t;
  wire [7:0] done;
  pattern_cases patterns (.done(done[0]));
  bound_cases bounds (.done(done[1]));
  leaf_cases leaves (.done(done[2]));
  member_cases members (.done(done[3]));
  frame_cases frames (.done(done[4]));
  force_cases forces (.done(done[5]));
  overlap_cases overlaps (.done(done[6]));
  tap_cases taps (.done(done[7]));
  initial begin
    wait (&done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
