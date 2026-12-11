module tilelink_props (
  input logic        clk,
  input logic        rst_n,
  input logic        a_valid,
  input logic [2:0]  a_op,
  input logic [1:0]  a_sz,
  input logic [3:0]  a_src,
  input logic [7:0]  a_addr,
  input logic [3:0]  a_mask,
  input logic [31:0] a_data,
  input logic        a_corrupt,
  input logic        d_ready
);
  logic        a_ready, d_valid, d_denied, d_corrupt;
  logic [2:0]  d_opcode;
  logic [3:0]  d_source;
  logic [31:0] d_data;
  logic [2:0]  cyc;
  logic [31:0] shadow_word, exp_dat;
  logic        exp_v, exp_den, exp_cor;
  logic [2:0]  exp_op;
  logic [3:0]  exp_src;

  mkTlulFormalTop dut (
    .CLK(clk),
    .RST_N(rst_n),
    .aIn_av(a_valid),
    .aIn_op(a_op),
    .aIn_sz(a_sz),
    .aIn_src(a_src),
    .aIn_addr(a_addr),
    .aIn_mask(a_mask),
    .aIn_data(a_data),
    .aIn_corrupt(a_corrupt),
    .aReady(a_ready),
    .dValid(d_valid),
    .dOpcode(d_opcode),
    .dSource(d_source),
    .dDenied(d_denied),
    .dData(d_data),
    .dCorrupt(d_corrupt),
    .dIn_dr(d_ready)
  );

  function automatic logic [31:0] apply_strb(logic [31:0] o, logic [31:0] n, logic [3:0] s);
    apply_strb[7:0]   = s[0] ? n[7:0]   : o[7:0];
    apply_strb[15:8]  = s[1] ? n[15:8]  : o[15:8];
    apply_strb[23:16] = s[2] ? n[23:16] : o[23:16];
    apply_strb[31:24] = s[3] ? n[31:24] : o[31:24];
  endfunction

  initial cyc = 3'd0;
  always @(*) assume (rst_n == (cyc != 3'd0));

  always @(posedge clk) begin
    cyc <= (cyc == 3'd7) ? 3'd7 : (cyc + 3'd1);
    if (!rst_n) begin
      shadow_word <= 32'd0;
      exp_v       <= 1'b0;
      exp_op      <= 3'd0;
      exp_src     <= 4'd0;
      exp_den     <= 1'b0;
      exp_cor     <= 1'b0;
      exp_dat     <= 32'd0;
    end else begin
      if (a_valid && a_ready) begin
        exp_v   <= 1'b1;
        exp_src <= a_src;
        if (a_op == 3'd4) begin
          exp_op  <= 3'd1;
          exp_den <= (a_addr != 8'h00);
          exp_cor <= (a_addr != 8'h00);
          exp_dat <= (a_addr == 8'h00) ? shadow_word : 32'd0;
        end else if ((a_op == 3'd0 || a_op == 3'd1) && !a_corrupt) begin
          exp_op  <= 3'd0;
          exp_den <= (a_addr != 8'h00);
          exp_cor <= 1'b0;
          exp_dat <= 32'd0;
          if (a_addr == 8'h00) begin
            shadow_word <= apply_strb(shadow_word, a_data, a_mask);
          end
        end else begin
          exp_op  <= (a_op == 3'd2 || a_op == 3'd3) ? 3'd1 : 3'd0;
          exp_den <= 1'b1;
          exp_cor <= (a_op == 3'd2 || a_op == 3'd3);
          exp_dat <= 32'd0;
        end
      end else if (d_valid && d_ready) begin
        exp_v <= 1'b0;
      end
    end
  end

  always @(posedge clk) if (rst_n) begin
    p_dvalid_match: assert (d_valid == exp_v);
    if (d_valid) begin
      p_source_echo:   assert (d_source == exp_src);
      p_opcode_map:    assert (d_opcode == exp_op);
      p_denied_match:  assert (d_denied == exp_den);
      p_corrupt_match: assert (d_corrupt == exp_cor);
      if (!d_denied && d_opcode == 3'd1) begin
        p_read_data: assert (d_data == exp_dat);
      end
    end
  end
endmodule
