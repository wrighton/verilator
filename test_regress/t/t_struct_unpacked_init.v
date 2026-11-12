// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv, expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv, expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  parameter P = 4'h5;

  typedef struct {  // Must be unpacked -- existing error check
    // Update ctor_var_reset to check instead of making a constructor
    bit [3:0] m_lo = P;
    bit [93:0] m_mid = '1;  // Wide
    bit [3:0] m_hi;
  } s_t;
  s_t s;

  typedef real numeric_t;
  localparam numeric_t REAL_P = 1.25;
  typedef struct {
    real value = 1.25;
    numeric_t parameterized = REAL_P;
    real negative = -2.5;
    real negative_zero = -0.0;
    real fraction = 1.0e-12;
    real zero;
    bit [6:0] guard7 = 7'h55;
    bit [32:0] q33 = 33'h1_0000_0001;
    bit [64:0] bits65 = 65'h1_2345_6789_abcd_ef01;
  } real_s;

  class RealHolder;
    real_s value;
    real_s values[2];
  endclass

  function automatic real local_real_default();
    real_s local_value;
    real result = local_value.value;
    local_value.value = 9.75;
    return result;
  endfunction

  real_s real_value;
  real_s real_values[2];

  typedef struct {
    s_t initialized = '{m_lo: 4'h9, m_mid: 94'h123, m_hi: 4'h2};
    s_t ordinary;
    bit [6:0] lanes[2] = '{7'd9, 7'd11};
  } nested_t;
  typedef struct {
    int queue_member[$];
    bit zero;
    bit [6:0] initialized_leaf = 7'd5;
    s_t initialized_nested = '{m_lo: 4'h9, m_mid: 94'h123, m_hi: 4'h2};
    s_t ordinary_nested;
    bit [6:0] initialized_lanes[2] = '{7'd9, 7'd11};
  } unsupported_default_t;

  int calls = 0;
  function automatic int invalid_index();
    calls++;
    return 3;
  endfunction

  typedef struct {
    string m_strg = "ab";
    string m_strg_esc = "a\"b\\c";
    string m_strg_none;
    real m_real = 1.1;
    real m_real_none;
    longint m_quad = 64'h1_2345_6789;
    int m_int = -3;
  } d_t;
  typedef struct {
    d_t m_in;
    string m_strg = "out";
  } nest_t;
  class Cls;
    d_t m_d;
  endclass

  function automatic void check_local();
    d_t loc;
    `checks(loc.m_strg, "ab");
    `checkr(loc.m_real, 1.1);
    `checkh(loc.m_quad, 64'h1_2345_6789);
  endfunction

  typedef enum bit [2:0] {
    A = 1,
    B = 2,
    C = 3
  } enum_t;
  typedef struct {
    bit [3:0] m_sub = 4'h5;
    bit [3:0] m_arr[2] = '{4'h1, 4'h2};
  } in_t;
  typedef struct {
    bit [6:0] m_arr[3:1] = '{7'h11, 7'h22, 7'h33};
    bit [30:0] m_rev[1:3] = '{31'h1, 31'h2, 31'h3};
    bit [3:0] m_dflt[3] = '{default: 4'h9};
    bit [3:0] m_md[2][3:1] = '{'{4'h1, 4'h2, 4'h3}, '{4'h4, 4'h5, 4'h6}};
    bit [64:0] m_wide[2] = '{65'h1_0000_0000_0001, 65'h5};
    string m_strg[2] = '{"x", "y\"z"};
    bit [3:0] m_q[$] = '{4'h1, 4'h2, 4'h3};
    bit [3:0] m_dyn[] = '{4'h4, 4'h5};
    bit [3:0] m_qq[$][$] = '{'{4'h1, 4'h2}, '{4'h3}};
    in_t m_eq[$] = '{'{m_sub: 4'h6, m_arr: '{4'h7, 4'h8}}, '{m_sub: 4'h9, m_arr: '{4'ha, 4'hb}}};
    enum_t m_en[2] = '{B, C};
    real m_re[2] = '{1.5, 2.5};
    int m_as[string] = '{"a": 1, "b": 2};
    in_t m_ae[string] = '{"k": '{m_sub: 4'h9, m_arr: '{4'h1, 4'h2}}};
    int m_wc[*] = '{4: 40, 5: 50};
    in_t m_ea[2] = '{'{m_sub: 4'hc, m_arr: '{4'hd, 4'he}}, '{m_sub: 4'hf, m_arr: '{4'h0, 4'h1}}};
    bit [3:0] m_none[2];
  } arr_t;
  typedef struct {in_t m_in = '{m_sub: 4'h7, m_arr: '{4'h3, 4'h4}};} outer_t;
  class ArrCls;
    arr_t m_a;
  endclass

  function automatic void check_arr(arr_t a);
    `checkh(a.m_arr[3], 7'h11);
    `checkh(a.m_arr[2], 7'h22);
    `checkh(a.m_arr[1], 7'h33);
    `checkh(a.m_rev[1], 31'h1);
    `checkh(a.m_rev[2], 31'h2);
    `checkh(a.m_rev[3], 31'h3);
    `checkh(a.m_dflt[0], 4'h9);
    `checkh(a.m_dflt[2], 4'h9);
    `checkh(a.m_md[0][1], 4'h3);
    `checkh(a.m_md[0][3], 4'h1);
    `checkh(a.m_md[1][1], 4'h6);
    `checkh(a.m_md[1][3], 4'h4);
    `checkh(a.m_wide[0], 65'h1_0000_0000_0001);
    `checkh(a.m_wide[1], 65'h5);
    `checks(a.m_strg[0], "x");
    `checks(a.m_strg[1], "y\"z");
    `checkh(a.m_q.size(), 3);
    `checkh(a.m_q[0], 4'h1);
    `checkh(a.m_q[2], 4'h3);
    `checkh(a.m_dyn.size(), 2);
    `checkh(a.m_dyn[1], 4'h5);
    `checkh(a.m_qq.size(), 2);
    `checkh(a.m_qq[0][1], 4'h2);
    `checkh(a.m_qq[1].size(), 1);
    `checkh(a.m_eq[1].m_sub, 4'h9);
    `checkh(a.m_eq[1].m_arr[0], 4'ha);
    `checkh(a.m_ea[0].m_arr[1], 4'he);
    `checkh(a.m_en[0], B);
    `checkh(a.m_en[1], C);
    `checkr(a.m_re[1], 2.5);
    `checkh(a.m_as.num(), 2);
    `checkh(a.m_as["b"], 2);
    `checkh(a.m_ae["k"].m_sub, 4'h9);
    `checkh(a.m_ae["k"].m_arr[1], 4'h2);
    `checkh(a.m_wc.num(), 2);
    `checkh(a.m_wc[5], 50);
    `checkh(a.m_ea[1].m_sub, 4'hf);
    `checkh(a.m_none[1], 4'h0);
  endfunction

  function automatic void check_local_arr();
    arr_t loc;
    check_arr(loc);
  endfunction

  initial begin
    arr_t a;
    arr_t aa[2];
    outer_t o;
    ArrCls c;
    c = new;
    check_arr(a);
    check_arr(aa[1]);
    check_arr(c.m_a);
    check_local_arr();
    `checkh(o.m_in.m_sub, 4'h7);
    `checkh(o.m_in.m_arr[0], 4'h3);
    `checkh(o.m_in.m_arr[1], 4'h4);
  end

  initial begin
    s_t fixed_a[3];
    s_t dynamic_a[];
    s_t queue_a[$];
    s_t matrix[2][3];
    s_t copy;
    s_t slice_a[2];
    nested_t nested[3];
    bit [6:0] zeros[3];
    string string_zeros[3];
    real real_zeros[3];
    unsupported_default_t unsupported[2][3];
    unsupported_default_t selected_defaults[3];
    int index;
    int inner_index;
    begin
      automatic RealHolder holder = new;
      automatic real_s explicit_value = '{3.75, 4.5, -4.25, 0.0, 0.0, 0.0, 7'h00, 33'h0, 65'h0};
      `checkh($realtobits(real_value.value), $realtobits(1.25));
      `checkh($realtobits(real_value.parameterized), $realtobits(1.25));
      `checkh($realtobits(real_values[1].negative), $realtobits(-2.5));
      `checkh($realtobits(real_values[0].negative_zero), 64'h8000_0000_0000_0000);
      `checkh($realtobits(real_value.fraction), $realtobits(1.0e-12));
      `checkh($realtobits(real_value.zero), 64'h0);
      `checkh(real_value.guard7, 7'h55);
      `checkh(real_values[1].q33, 33'h1_0000_0001);
      `checkh(real_values[0].bits65, 65'h1_2345_6789_abcd_ef01);
      `checkh($realtobits(holder.value.value), $realtobits(1.25));
      `checkh($realtobits(holder.values[1].parameterized), $realtobits(1.25));
      `checkh($realtobits(holder.values[0].negative), $realtobits(-2.5));
      `checkh($realtobits(holder.value.negative_zero), 64'h8000_0000_0000_0000);
      `checkh($realtobits(local_real_default()), $realtobits(1.25));
      `checkh($realtobits(local_real_default()), $realtobits(1.25));
      `checkh($realtobits(explicit_value.value), $realtobits(3.75));
      `checkh($realtobits(explicit_value.negative_zero), 64'h0);
      `checkh(explicit_value.guard7, 7'h00);
    end
    $display("%p", s);
    `checkh(s.m_lo, 4'h5);
    `checkh(s.m_mid, ~94'h0);
    `checkh(s.m_hi, 4'h0);
    s.m_mid = 94'ha;
    s.m_hi = 4'hb;
    $display("%p", s);
    `checkh(s.m_lo, 4'h5);
    `checkh(s.m_mid, 94'ha);
    `checkh(s.m_hi, 4'hb);

    // Nonexistent entries use declaration-initialized member values, not leaf-type zeroes
    // (IEEE 1800-2023 7.4.5, Table 7-1 and 7.2.2).
    dynamic_a = new[3];
    for (int n = 0; n < 3; n++) begin
      fixed_a[n] = '{m_lo: 4'(n + 1), m_mid: 94'(n + 10), m_hi: 4'(n + 5)};
      dynamic_a[n] = fixed_a[n];
      queue_a.push_back(fixed_a[n]);
      nested[n].initialized = fixed_a[n];
      nested[n].ordinary = fixed_a[n];
      nested[n].lanes = '{7'd3, 7'd4};
      zeros[n] = 7'(n + 17);
      selected_defaults[n].initialized_leaf = 7'(n + 1);
      selected_defaults[n].initialized_nested = fixed_a[n];
      selected_defaults[n].ordinary_nested = fixed_a[n];
      selected_defaults[n].initialized_lanes = '{7'd3, 7'd4};
    end
    matrix[0][0] = fixed_a[0];
    for (int step = 0; step < 5; step++) begin
      index = step - 1;
      inner_index = step % 2;
      copy = fixed_a[index];
      slice_a = fixed_a[index+:2];
      if (index < 0 || index >= 3) begin
        `checkh(fixed_a[index].m_lo, P);
        `checkh(fixed_a[index].m_mid, ~94'h0);
        `checkh(fixed_a[index].m_hi, 4'h0);
        `checkh(fixed_a[index].m_lo[2:0], 3'h5);
        `checkh(copy.m_lo, P);
        `checkh(copy.m_mid, ~94'h0);
        `checkh(copy.m_hi, 4'h0);
        `checkh(dynamic_a[index].m_lo, P);
        `checkh(dynamic_a[index].m_mid, ~94'h0);
        `checkh(queue_a[index].m_lo, P);
        `checkh(queue_a[index].m_mid, ~94'h0);
        `checkh(nested[index].initialized.m_lo, 4'h9);
        `checkh(nested[index].initialized.m_mid, 94'h123);
        `checkh(nested[index].initialized.m_hi, 4'h2);
        `checkh(nested[index].ordinary.m_lo, P);
        `checkh(nested[index].ordinary.m_mid, ~94'h0);
        `checkh(nested[index].lanes[inner_index], inner_index == 0 ? 7'd9 : 7'd11);
        `checkh(zeros[index], 7'd0);
        // Unrelated queue storage must not hide an initialized selected member.
        `checkh(selected_defaults[index].initialized_leaf, 7'd5);
        `checkh(selected_defaults[index].initialized_leaf[2:0], 3'h5);
        `checkh(selected_defaults[index].initialized_nested.m_lo, 4'h9);
        `checkh(selected_defaults[index].initialized_nested.m_mid, 94'h123);
        `checkh(selected_defaults[index].ordinary_nested.m_lo, P);
        `checkh(selected_defaults[index].initialized_lanes[inner_index],
                inner_index == 0 ? 7'd9 : 7'd11);
        `checks(string_zeros[index], "");
        `checkh($realtobits(real_zeros[index]), 64'd0);
        fixed_a[index].m_lo = 4'hf;
        dynamic_a[index].m_lo = 4'hf;
        selected_defaults[index].initialized_leaf = 7'd63;
        `checkh(selected_defaults[0].initialized_leaf, 7'd1);
        `checkh(selected_defaults[index].initialized_leaf, 7'd5);
        // Queue [$+1] writes append; only the negative index is a no-op.
        if (index < 0) queue_a[index].m_lo = 4'hf;
        `checkh(fixed_a[0].m_lo, 4'h1);
        `checkh(dynamic_a[0].m_lo, 4'h1);
        `checkh(queue_a[0].m_lo, 4'h1);
        `checkh(queue_a.size(), 3);
        `checkh(fixed_a[index].m_lo, P);
        `checkh(dynamic_a[index].m_lo, P);
        `checkh(queue_a[index].m_lo, P);
      end
      else begin
        `checkh(fixed_a[index].m_lo, 4'(index + 1));
        `checkh(copy.m_mid, 94'(index + 10));
        `checkh(copy.m_hi, 4'(index + 5));
        `checkh(dynamic_a[index].m_lo, 4'(index + 1));
        `checkh(queue_a[index].m_lo, 4'(index + 1));
        `checkh(nested[index].initialized.m_lo, 4'(index + 1));
        `checkh(nested[index].lanes[inner_index], inner_index == 0 ? 7'd3 : 7'd4);
        `checkh(zeros[index], 7'(index + 17));
        `checkh(selected_defaults[index].initialized_leaf, 7'(index + 1));
        `checkh(selected_defaults[index].initialized_nested.m_lo, 4'(index + 1));
        `checkh(selected_defaults[index].initialized_lanes[inner_index],
                inner_index == 0 ? 7'd3 : 7'd4);
      end
      if (index == 0 || index == 1) begin
        `checkh(slice_a[0].m_lo, 4'(index + 1));
        `checkh(slice_a[1].m_lo, 4'(index + 2));
      end
      else begin
        `checkh(slice_a[0].m_lo, P);
        `checkh(slice_a[1].m_lo, P);
        `checkh(slice_a[0].m_mid, ~94'h0);
        `checkh(slice_a[1].m_mid, ~94'h0);
      end
    end
    index = 2;
    inner_index = 0;
    `checkh(matrix[index][inner_index].m_lo, P);
    `checkh(matrix[index][inner_index].m_mid, ~94'h0);
    // Preserve the existing scalar fallback when a containing aggregate has no
    // representable queue default in this builder; this does not add queue-value support.
    `checkh(unsupported[index][inner_index].zero, 1'b0);
    index = 0;
    inner_index = 3;
    `checkh(matrix[index][inner_index].m_lo, P);
    `checkh(fixed_a[invalid_index()].m_lo, P);
    `checkh(calls, 1);
    begin
      d_t d;
      d_t da[2];
      nest_t n;
      Cls c;
      c = new;
      $display("%p", d);
      `checks(d.m_strg, "ab");
      `checks(d.m_strg_esc, "a\"b\\c");
      `checks(d.m_strg_none, "");
      `checkr(d.m_real, 1.1);
      `checkr(d.m_real_none, 0.0);
      `checkh(d.m_quad, 64'h1_2345_6789);
      `checkh(d.m_int, -3);
      `checks(da[1].m_strg, "ab");
      `checkr(da[1].m_real, 1.1);
      `checkh(da[1].m_quad, 64'h1_2345_6789);
      `checks(c.m_d.m_strg, "ab");
      `checkr(c.m_d.m_real, 1.1);
      `checks(n.m_in.m_strg, "ab");
      `checkr(n.m_in.m_real, 1.1);
      `checkh(n.m_in.m_quad, 64'h1_2345_6789);
      `checks(n.m_strg, "out");
      d.m_strg = "cd";
      d.m_real = 3.3;
      `checks(d.m_strg, "cd");
      `checkr(d.m_real, 3.3);
      check_local();
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
