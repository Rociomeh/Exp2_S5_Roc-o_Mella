SET SERVEROUTPUT ON;

VARIABLE b_periodo NUMBER;
EXEC :b_periodo := 2026; 

DECLARE
    TYPE t_transacciones IS VARRAY(2) OF VARCHAR2(50);
    v_tipos_trans t_transacciones := t_transacciones('Avance en Efectivo', 'Súper Avance en Efectivo');

    TYPE r_resumen IS RECORD (
        mes_anno VARCHAR2(10),
        tipo_trans VARCHAR2(50),
        monto_total NUMBER,
        aporte_total NUMBER
    );
    reg_resumen r_resumen;

    CURSOR c_detalle IS
        SELECT 
            c.numrun, c.dvrun, t.nro_tarjeta, t.nro_transaccion, 
            t.fecha_transaccion, tp.nombre_tptran_tarjeta, t.monto_total_transaccion
        FROM cliente c
        JOIN tarjeta_cliente tc ON c.numrun = tc.numrun
        JOIN transaccion_tarjeta_cliente t ON tc.nro_tarjeta = t.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = :b_periodo - 1
        AND tp.nombre_tptran_tarjeta IN (v_tipos_trans(1), v_tipos_trans(2))
        ORDER BY t.fecha_transaccion ASC, c.numrun ASC;

    CURSOR c_resumen(p_mes NUMBER, p_anno NUMBER, p_tipo VARCHAR2) IS
        SELECT 
            TO_CHAR(fecha_transaccion, 'MMYYYY'),
            nombre_tptran_tarjeta,
            SUM(monto_total_transaccion)
        FROM transaccion_tarjeta_cliente t
        JOIN tipo_transaccion_tarjeta tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(MONTH FROM t.fecha_transaccion) = p_mes
        AND EXTRACT(YEAR FROM t.fecha_transaccion) = p_anno
        AND tp.nombre_tptran_tarjeta = p_tipo
        GROUP BY TO_CHAR(fecha_transaccion, 'MMYYYY'), nombre_tptran_tarjeta;

    v_porc_aporte NUMBER;
    v_monto_aporte NUMBER;
    v_iteraciones NUMBER := 0;
    
    e_sin_datos EXCEPTION;

BEGIN
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

    FOR reg IN c_detalle LOOP
        BEGIN
            SELECT (porc_aporte_sbif / 100) INTO v_porc_aporte
            FROM tramo_aporte_sbif
            WHERE reg.monto_total_transaccion BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

            v_monto_aporte := ROUND(reg.monto_total_transaccion * v_porc_aporte);

            INSERT INTO DETALLE_APORTE_SBIF (numrun, dvrun, nro_tarjeta, nro_transaccion, fecha_transaccion, tipo_transaccion, monto_transaccion, aporte_sbif)
            VALUES (reg.numrun, reg.dvrun, reg.nro_tarjeta, reg.nro_transaccion, 
                    reg.fecha_transaccion, reg.nombre_tptran_tarjeta, 
                    reg.monto_total_transaccion, v_monto_aporte);
            
            v_iteraciones := v_iteraciones + 1;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN NULL; 
        END;
    END LOOP;

    FOR m IN 1..12 LOOP
        FOR t IN 1..v_tipos_trans.COUNT LOOP
            OPEN c_resumen(m, :b_periodo - 1, v_tipos_trans(t));
            FETCH c_resumen INTO reg_resumen.mes_anno, reg_resumen.tipo_trans, reg_resumen.monto_total;
            
            IF c_resumen%FOUND THEN
                SELECT SUM(aporte_sbif) INTO reg_resumen.aporte_total
                FROM DETALLE_APORTE_SBIF
                WHERE TO_CHAR(fecha_transaccion, 'MMYYYY') = reg_resumen.mes_anno
                AND tipo_transaccion = reg_resumen.tipo_trans;

                INSERT INTO RESUMEN_APORTE_SBIF (mes_anno, tipo_transaccion, monto_total_transacciones, aporte_total_abif)
                VALUES (reg_resumen.mes_anno, reg_resumen.tipo_trans, 
                        reg_resumen.monto_total, reg_resumen.aporte_total);
            END IF;
            CLOSE c_resumen;
        END LOOP;
    END LOOP;

    IF v_iteraciones > 0 THEN
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('PROCESO TERMINADO. Registros: ' || v_iteraciones);
    ELSE
        DBMS_OUTPUT.PUT_LINE('No se procesaron datos. Verifique el año.');
    END IF;

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error: ' || SQLERRM);
        ROLLBACK;
END;
/

SELECT 
    numrun || '-' || dvrun AS "RUN", 
    nro_tarjeta, 
    tipo_transaccion, 
    monto_transaccion AS "MONTO", 
    aporte_sbif AS "APORTE" 
FROM DETALLE_APORTE_SBIF 
ORDER BY fecha_transaccion;

SELECT 
    mes_anno, 
    tipo_transaccion, 
    monto_total_transacciones AS "TOTAL MONTO", 
    aporte_total_abif AS "TOTAL APORTE" 
FROM RESUMEN_APORTE_SBIF 
ORDER BY mes_anno;