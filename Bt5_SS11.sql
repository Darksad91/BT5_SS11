USE RikkeiClinicDB;

-- 1. Giả định cấu trúc bảng dữ liệu (Để thực thi code)
-- Bảng khoa phòng
CREATE TABLE Departments (
    dept_id INT PRIMARY KEY,
    dept_name VARCHAR(100)
);

-- Bảng giường bệnh
CREATE TABLE Beds (
    bed_id INT PRIMARY KEY,
    dept_id INT,
    status VARCHAR(20) DEFAULT 'Available', -- 'Available', 'Occupied'
    FOREIGN KEY (dept_id) REFERENCES Departments(dept_id)
);

-- Bảng hồ sơ bệnh nhân hiện tại
CREATE TABLE Patients (
    patient_id INT PRIMARY KEY,
    current_bed_id INT,
    status VARCHAR(20), -- 'Active', 'Completed'
    FOREIGN KEY (current_bed_id) REFERENCES Beds(bed_id)
);

-- 2. Viết mã nguồn SQL các Procedure
DELIMITER //

-- PROCEDURE PHỤ: DÒ TÌM GIƯỜNG TRỐNG
CREATE PROCEDURE FindAvailableBed(
    IN p_dept_id INT,
    OUT p_bed_id INT
)
BEGIN
    -- Lấy ra giường trống đầu tiên của khoa chỉ định
    SET p_bed_id = NULL;
    SELECT bed_id INTO p_bed_id
    FROM Beds
    WHERE dept_id = p_dept_id AND status = 'Available'
    LIMIT 1;
END //

-- PROCEDURE MASTER: ĐIỀU PHỐI CHUYỂN GIƯỜNG TỰ ĐỘNG
CREATE PROCEDURE TransferPatientDepartment(
    IN p_patient_id INT,
    IN p_dept_id INT,
    OUT p_new_bed_id INT,
    OUT p_status_message VARCHAR(150)
)
BEGIN
    -- Khai báo các biến cục bộ quản lý logic
    DECLARE v_current_bed_id INT;
    DECLARE v_patient_status VARCHAR(20);
    DECLARE v_dept_exists INT DEFAULT 0;
    DECLARE v_dept_name VARCHAR(100);

    -- Cấu hình bẫy lỗi hệ thống tự động Rollback nếu có lỗi ngoại lệ SQL xảy ra
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SET p_new_bed_id = NULL;
        SET p_status_message = 'Lỗi hệ thống: Giao dịch bị hủy bỏ';
    END;

    -- Bắt đầu chu trình Transaction quản lý an toàn dữ liệu
    START TRANSACTION;

    -- 1. Kiểm tra trạng thái hồ sơ bệnh nhân (Bẫy dữ liệu xuất viện)
    SELECT current_bed_id, status INTO v_current_bed_id, v_patient_status
    FROM Patients WHERE patient_id = p_patient_id;

    IF v_patient_status IS NULL THEN
        SET p_new_bed_id = NULL;
        SET p_status_message = 'Từ chối: Bệnh nhân không tồn tại';
        ROLLBACK;
    ELSEIF v_patient_status = 'Completed' THEN
        SET p_new_bed_id = NULL;
        SET p_status_message = 'Từ chối: Bệnh nhân đã làm thủ tục xuất viện';
        ROLLBACK;
    ELSE
        -- 2. Kiểm tra mã khoa tồn tại
        SELECT COUNT(*), MAX(dept_name) INTO v_dept_exists, v_dept_name 
        FROM Departments WHERE dept_id = p_dept_id;

        IF v_dept_exists = 0 THEN
            SET p_new_bed_id = NULL;
            SET p_status_message = 'Từ chối: Khoa chuyển đến không tồn tại';
            ROLLBACK;
        ELSE
            -- 3. Gọi thủ tục phụ để kiểm tra bẫy Overbooking (Hết giường)
            CALL FindAvailableBed(p_dept_id, p_new_bed_id);

            IF p_new_bed_id IS NULL THEN
                SET p_status_message = CONCAT('Từ chối: Khoa ', v_dept_name, ' đã hết giường');
                ROLLBACK;
            ELSE
                -- 4. Thực hiện chuỗi tác vụ chuyển giường (An toàn dữ liệu tuyệt đối)
                -- Giải phóng giường cũ (nếu có)
                IF v_current_bed_id IS NOT NULL THEN
                    UPDATE Beds SET status = 'Available' WHERE bed_id = v_current_bed_id;
                END IF;

                -- Cập nhật thông tin giường mới cho bệnh nhân
                UPDATE Patients SET current_bed_id = p_new_bed_id WHERE patient_id = p_patient_id;

                -- Khóa trạng thái giường mới thành Occupied để chống đụng độ
                UPDATE Beds SET status = 'Occupied' WHERE bed_id = p_new_bed_id;

                -- Hoàn tất giao dịch thành công
                COMMIT;
                SET p_status_message = 'Chuyển khoa và cấp giường mới thành công';
            END IF;
        END IF;
    END IF;
END //

DELIMITER ;

-- 3. Kịch bản kiểm thử (Nghiệm thu)
SET @assigned_bed = 0;
SET @result_msg = '';

-- Ca 1: Chuyển khoa thành công
CALL TransferPatientDepartment(1, 101, @assigned_bed, @result_msg);
SELECT @assigned_bed AS MaGiuongMoi, @result_msg AS KetQua;

-- Ca 2: Bẫy hết giường trống
CALL TransferPatientDepartment(2, 102, @assigned_bed, @result_msg);
SELECT @assigned_bed AS MaGiuongMoi, @result_msg AS KetQua;

-- Ca 3: Bẫy bệnh nhân đã xuất viện
CALL TransferPatientDepartment(3, 101, @assigned_bed, @result_msg);
SELECT @assigned_bed AS MaGiuongMoi, @result_msg AS KetQua;

-- Ca 4: Chuyển vào mã khoa Dept_ID không tồn tại
CALL TransferPatientDepartment(1, 999, @assigned_bed, @result_msg);
SELECT @assigned_bed AS MaGiuongMoi, @result_msg AS KetQua;
