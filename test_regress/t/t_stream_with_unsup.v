// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  byte unsigned data[];
  byte unsigned more[];
  byte unsigned f[5:2];
  int n;
  logic clk;
  always @(posedge clk) {>>{data with [0:n-1]}} <= 16'h1234;
  int calls;
  function int width();
    ++calls;
    return 2;
  endfunction
  initial begin
    n = 2;
    {>>{f with [n+:2]}} = 16'h1234;
    {>>{data with [0:$]}} = 16'h1234;
    {>>{more, data with [0:n-1]}} = 32'h12345678;
    {>>{{<<8{data with [0:n-1]}}}} = 16'h1234;
    more = {>>{data with [n-:width()]}};
  end
endmodule
