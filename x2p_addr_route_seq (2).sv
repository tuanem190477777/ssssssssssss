`ifndef X2P_ADDR_ROUTE_SEQ_SV
`define X2P_ADDR_ROUTE_SEQ_SV

class x2p_addr_route_seq extends svt_axi_master_base_sequence;
  `uvm_object_utils(x2p_addr_route_seq)

  // Lab 02 base addresses in PS0 through PS31 order.
  localparam int PORTS = 32;
  const bit [31:0] slave_base[PORTS] = '{
    32'hA400_0000, 32'hA410_0000, 32'hA420_0000, 32'hA430_0000,
    32'hA440_0000, 32'hA450_0000, 32'hA460_0000, 32'hA470_0000,
    32'hA480_0000, 32'hA490_0000, 32'hA4A0_0000, 32'hA4B0_0000,
    32'hA4C0_0000, 32'hA4D0_0000, 32'hA4E0_0000, 32'hA4F0_0000,
    32'hA500_0000, 32'hA510_0000, 32'hA520_0000, 32'hA530_0000,
    32'hA540_0000, 32'hA550_0000, 32'hA560_0000, 32'hA570_0000,
    32'hA580_0000, 32'hA590_0000, 32'hA5A0_0000, 32'h99B0_0000,
    32'h99C0_0000, 32'h99D0_0000, 32'h99E0_0000, 32'h99F0_0000
  };
  const bit [31:0] route_offsets[3] = '{32'h000, 32'h200, 32'h3FC};
  time response_timeout = 1ms;

  function new(string name = "x2p_addr_route_seq");
    super.new(name);
  endfunction

  protected task wait_for_response(string direction, bit [31:0] address);
    // Isolate disable fork from other sequence processes.
    fork
      begin
        fork
          get_response(rsp);
          begin
            #(response_timeout);
            `uvm_fatal("X2P_SWEEP_TIMEOUT",
                       $sformatf("%s response missing for AXI addr=0x%08h",
                                 direction, address))
          end
        join_any
        disable fork;
      end
    join
  endtask

  protected task write_slave(int port_index, int offset_index);
    bit [31:0] access_addr;
    bit [31:0] write_data;
    bit [7:0] request_id;
    request_id = 8'($urandom);

    access_addr = slave_base[port_index] + route_offsets[offset_index];
    write_data = ($urandom & 32'hFFFF_FF80) | 32'(port_index*3 + offset_index);
    `uvm_info("X2P_SWEEP", $sformatf("WRITE PS%0d", port_index), UVM_LOW)
    // Supply one logical 32-bit word in the VIP transaction.
    `uvm_create(req)
    start_item(req);
    if (!req.randomize() with {
      xact_type        == svt_axi_transaction::WRITE;
      addr             == local::access_addr;
      id               == local::request_id;
      burst_type       == svt_axi_transaction::INCR;
      burst_size       == svt_axi_transaction::BURST_SIZE_32BIT;
      burst_length     == 1;
      data_before_addr == 0;
      data.size()      == 1;
      data[0]          == local::write_data;
      wstrb.size()     == 1;
      wstrb[0]         == 8'h0F;
    }) begin
      `uvm_fatal("WR_RD_RAND", "Could not randomize the AXI write")
    end
    `uvm_info("WR_RD_SEQ",
              $sformatf("WRITE addr=0x%08h data=0x%08h wstrb=0x%02h",
                        access_addr, write_data, req.wstrb[0]), UVM_LOW)
    finish_item(req);

    // Wait for the write response before sending the read.
    wait_for_response("WRITE", access_addr);
    if (rsp == null)
      `uvm_fatal("WR_RD_BRESP", "Missing write response")
    if (rsp.bresp !== svt_axi_transaction::OKAY)
      `uvm_error("WR_RD_BRESP", $sformatf("Expected OKAY, got %s", rsp.bresp.name()))
    `uvm_info("WR_RD_SEQ", "Write response received", UVM_LOW)
  endtask

  protected task read_slave(int port_index, int offset_index);
    bit [31:0] access_addr;
    bit [7:0] request_id;
    request_id = 8'($urandom);

    access_addr = slave_base[port_index] + route_offsets[offset_index];
    `uvm_info("X2P_SWEEP", $sformatf("READ PS%0d", port_index), UVM_LOW)
    `uvm_create(req)
    start_item(req);
    if (!req.randomize() with {
      xact_type    == svt_axi_transaction::READ;
      addr         == local::access_addr;
      id           == local::request_id;
      burst_type   == svt_axi_transaction::INCR;
      burst_size   == svt_axi_transaction::BURST_SIZE_32BIT;
      burst_length == 1;
    }) begin
      `uvm_fatal("WR_RD_RAND", "Could not randomize the AXI read")
    end
    `uvm_info("WR_RD_SEQ", $sformatf("READ addr=0x%08h", access_addr), UVM_LOW)
    finish_item(req);
    wait_for_response("READ", access_addr);
    if (rsp == null)
      `uvm_fatal("WR_RD_RRESP", "Missing read response")
    if (rsp.rresp.size() != 1)
      `uvm_error("WR_RD_RRESP", $sformatf("Expected one read response beat, got %0d",
                                         rsp.rresp.size()))
    else if (rsp.rresp[0] !== svt_axi_transaction::OKAY)
      `uvm_error("WR_RD_RRESP", $sformatf("Expected OKAY, got %s", rsp.rresp[0].name()))
    `uvm_info("WR_RD_SEQ", "Read response received", UVM_LOW)
  endtask

  virtual task body();
    int locations[$];

    super.body();
    for (int i = 0; i < PORTS * $size(route_offsets); i++)
      locations.push_back(i);
    locations.shuffle();

    foreach (locations[i])
      write_slave(locations[i] / $size(route_offsets),
                  locations[i] % $size(route_offsets));

    // Reverse the shuffled write order so adjacent traffic differs by seed.
    locations.reverse();
    foreach (locations[i])
      read_slave(locations[i] / $size(route_offsets),
                 locations[i] % $size(route_offsets));

    `uvm_info("X2P_SWEEP", "Completed 96 writes and 96 reads", UVM_LOW)
  endtask
endclass

`endif
